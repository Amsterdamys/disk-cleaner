import 'dart:async';
import 'dart:isolate';

import 'disk/disk_reader.dart';
import 'evidence/open_files.dart';
import 'evidence/usage.dart';
import 'guard/guard.dart';
import 'items/item.dart';
import 'items/recogniser.dart';
import 'kb/paths.dart';
import 'kb/rule_loader.dart';
import 'plan/solver.dart';
import 'platform/platform_services.dart';
import 'platform/process_runner.dart';
import 'scan/scanner.dart';
import 'scan/tree.dart';
import 'store/store.dart';
import 'verdict/judge.dart';

/// Everything an analysis needs. It is sent to another isolate, so [reader] and [runner]
/// are functions that make the real thing there.
class AnalysisInput {
  const AnalysisInput({
    required this.reader,
    required this.runner,
    required this.paths,
    required this.settings,
    required this.volume,
    required this.apps,
    required this.ruleTexts,
    required this.appData,
    required this.now,
    this.isolates = 8,
    this.roots,
    this.storeFolder,
  });

  final DiskReader Function() reader;
  final ProcessRunner Function() runner;
  final UserPaths paths;
  final Settings settings;
  final VolumeFacts volume;
  final List<RunningApp> apps;
  final Map<String, String> ruleTexts;
  final String appData;
  final DateTime now;
  final int isolates;

  /// What to scan; the usual places when null.
  final List<String>? roots;

  /// Where to save the scan; null saves nothing.
  final String? storeFolder;
}

/// A line of "why the disk is full": a category, or one unknown thing.
class CategoryRow {
  const CategoryRow(this.name, this.line, this.bytes, this.canGo, {this.itemId});
  final String name, line;
  final int bytes;
  final Map<Tier, int> canGo;

  /// Set when the row is one unknown thing.
  final String? itemId;
}

/// A folder of at least 500 MB.
class TreeRow {
  const TreeRow(this.path, this.name, this.bytes, this.children, {this.itemId, this.tier});
  final String path, name;
  final int bytes;
  final String? itemId;
  final Tier? tier;
  final List<TreeRow> children;
}

class Analysis {
  /// Works out the categories.
  Analysis.of({
    required this.finished,
    required this.volume,
    required this.items,
    required this.tree,
    required this.unreadBytes,
    required this.unreadable,
    this.historyProblem,
    DateTime? at,
  }) : at = at ?? finished,
       categories = _categories(items, at ?? finished);

  /// The same scan with other verdicts.
  Analysis withItems(List<JudgedItem> items) {
    final tiers = {for (final j in items) j.item.id: j.verdict.tier};
    TreeRow row(TreeRow r) => TreeRow(
      r.path,
      r.name,
      r.bytes,
      [for (final c in r.children) row(c)],
      itemId: r.itemId,
      tier: tiers[r.itemId],
    );
    return Analysis.of(
      finished: finished,
      volume: volume,
      items: items,
      tree: [for (final r in tree) row(r)],
      unreadBytes: unreadBytes,
      unreadable: unreadable,
      historyProblem: historyProblem,
      at: at,
    );
  }

  final DateTime finished;

  /// The moment that ages are counted from.
  final DateTime at;
  final VolumeFacts volume;

  /// Biggest first.
  final List<JudgedItem> items;
  final List<CategoryRow> categories;
  final List<TreeRow> tree;

  /// In use, but in no folder this app could read: macOS itself, mostly.
  final int unreadBytes;
  final List<String> unreadable;
  final String? historyProblem;

  /// What could go, by tier.
  Map<Tier, int> get totals => _canGo(items);
}

const _treeFrom = 500000000;

Map<Tier, int> _canGo(Iterable<JudgedItem> items) {
  final out = <Tier, int>{};
  for (final j in items) {
    final action = defaultAction(j.item);
    if (action == null || j.verdict.tier == Tier.notOffered) continue;
    out[j.verdict.tier] = (out[j.verdict.tier] ?? 0) + action.bytes;
  }
  return out;
}

/// Scan, recognise, collect evidence, judge (design §8.3), in the calling isolate.
Future<Analysis> analyseHere(
  AnalysisInput input, {
  void Function(ScanProgress)? onProgress,
  CancelToken? cancel,
}) async {
  final disk = input.reader();
  final run = input.runner();
  final rules = loadRules(input.ruleTexts, input.paths.variables);
  final guard = Guard(input.paths, appData: input.appData, neverTouch: input.settings.neverTouch);
  final scan = await Scanner(
    input.reader,
    isolates: input.isolates,
  ).scan(input.roots ?? scanRoots(input.paths.home), onProgress: onProgress, cancel: cancel);

  final (found, open) = await (
    recognise(
      RecogniserInput(
        scan: scan,
        rules: rules,
        disk: disk,
        guard: guard,
        apps: input.apps,
        run: run,
        now: input.now,
        paths: input.paths,
        staleDays: input.settings.staleDays,
        candidateBytes: input.settings.candidateBytes,
      ),
    ),
    OpenFiles.snapshot(run),
  ).wait;
  if (cancel?.cancelled ?? false) throw ScanCancelled();
  final items = [for (final i in found) JudgedItem(i, judge(i, guard, open, input.now))];

  String? historyProblem;
  if (input.storeFolder != null) {
    final store = Store.open(input.storeFolder!);
    historyProblem = store.lastProblem;
    if (historyProblem == null &&
        !store.saveScan(scan, items, input.volume.used, input.volume.free))
      historyProblem = store.lastProblem;
    store.close();
  }

  final counted = scan.roots.fold(0, (s, r) => s + r.bytes);
  final unread = input.volume.used - counted;
  return Analysis.of(
    finished: scan.finished,
    volume: input.volume,
    items: items,
    tree: _tree(scan, items),
    unreadBytes: unread < 0 ? 0 : unread,
    unreadable: scan.unreadable,
    historyProblem: historyProblem,
    at: input.now,
  );
}

List<CategoryRow> _categories(List<JudgedItem> items, DateTime now) {
  final groups = <String, List<JudgedItem>>{};
  final rows = <CategoryRow>[];
  for (final j in items) {
    if (j.item.candidate) {
      rows.add(
        CategoryRow(j.item.title, j.item.what, j.item.bytes, _canGo([j]), itemId: j.item.id),
      );
    } else {
      groups.putIfAbsent(j.item.category, () => []).add(j);
    }
  }
  groups.forEach((name, list) {
    final bytes = list.fold(0, (s, j) => s + j.item.bytes);
    rows.add(CategoryRow(name, _line(name, list, now), bytes, _canGo(list)));
  });
  return rows..sort((a, b) => b.bytes.compareTo(a.bytes));
}

/// The one fact that matters most about a group.
String _line(String category, List<JudgedItem> items, DateTime now) {
  if (category == 'Project dependencies and build output') {
    final idle = items.where((j) => j.verdict.tier == Tier.t0).length;
    return '${items.length} ${items.length == 1 ? 'project' : 'projects'}, $idle of them idle';
  }
  if (items.length == 1) {
    final only = items.single;
    return only.verdict.reason.startsWith('in use by')
        ? _capital(only.verdict.reason)
        : only.item.what;
  }
  final unused = items.where((j) => j.verdict.tier == Tier.t1 && j.item.lastUsed != null).toList();
  if (unused.isNotEmpty) {
    final days = unused
        .map((j) => now.difference(j.item.lastUsed!).inDays)
        .reduce((a, b) => a < b ? a : b);
    return '${items.length} things, ${unused.length} not used for $days days';
  }
  return '${items.length} things, the largest: ${items.first.item.title}';
}

String _capital(String s) => s[0].toUpperCase() + s.substring(1);

List<TreeRow> _tree(ScanResult scan, List<JudgedItem> items) {
  final byPath = {
    for (final j in items)
      for (final p in j.item.paths) p: j,
  };
  TreeRow row(DirNode n, String path) {
    final j = byPath[path];
    return TreeRow(
      path,
      n.name,
      n.bytes,
      _bySize([
        for (final c in n.children)
          if (c.bytes >= _treeFrom) row(c, '$path/${c.name}'),
      ]),
      itemId: j?.item.id,
      tier: j?.verdict.tier,
    );
  }

  return _bySize([for (final r in scan.roots) row(r, r.name)]);
}

List<TreeRow> _bySize(List<TreeRow> rows) => rows..sort((a, b) => b.bytes.compareTo(a.bytes));

/// [analyseHere] in an isolate of its own, so that the window stays smooth.
Future<Analysis> analyse(
  AnalysisInput input, {
  void Function(ScanProgress)? onProgress,
  CancelToken? cancel,
}) async {
  final inbox = ReceivePort();
  final isolate = await Isolate.spawn(_analyseIn, (inbox.sendPort, input), onError: inbox.sendPort);
  SendPort? control;
  var told = false;
  void tellCancel() {
    if (told || control == null || !(cancel?.cancelled ?? false)) return;
    told = true;
    control.send(null);
  }

  final poll = Timer.periodic(const Duration(milliseconds: 50), (_) => tellCancel());
  try {
    await for (final message in inbox) {
      switch (message) {
        case final SendPort port:
          control = port;
          tellCancel();
        case final ScanProgress p:
          onProgress?.call(p);
        case final Analysis a:
          // It may have finished before it heard of the cancel.
          if (cancel?.cancelled ?? false) throw ScanCancelled();
          return a;
        case ScanCancelled():
          throw ScanCancelled();
        case [final error, final stack]:
          throw RemoteError('$error', '$stack');
      }
    }
    throw StateError('the analysis ended without a result');
  } finally {
    poll.cancel();
    inbox.close();
    // It ends by itself after a result or a cancel; its workers end with it.
    isolate.kill(priority: Isolate.beforeNextEvent);
  }
}

Future<void> _analyseIn((SendPort, AnalysisInput) start) async {
  final (out, input) = start;
  final cancel = CancelToken();
  final control = ReceivePort()..listen((_) => cancel.cancel());
  out.send(control.sendPort);
  try {
    out.send(await analyseHere(input, onProgress: out.send, cancel: cancel));
  } on ScanCancelled catch (e) {
    out.send(e);
  } finally {
    control.close();
  }
}
