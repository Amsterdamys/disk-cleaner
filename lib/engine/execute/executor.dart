import 'dart:io';
import 'dart:isolate';

import '../disk/bulk_disk_reader.dart';
import '../disk/disk_reader.dart';
import '../disk/size.dart';
import '../evidence/git_state.dart';
import '../evidence/open_files.dart';
import '../evidence/usage.dart';
import '../evidence/worktrees.dart';
import '../guard/fingerprint.dart';
import '../guard/guard.dart';
import '../items/item.dart';
import '../plan/plan.dart';
import '../platform/platform_services.dart';
import '../platform/process_runner.dart';
import '../store/store.dart';
import 'gap.dart';
import 'remover.dart';

class RowResult {
  const RowResult(this.row, {this.freed = 0, this.skipped, this.error});
  final PlanRow row;

  /// Measured on the disk.
  final int freed;

  /// Why it was left alone; null when it was not.
  final String? skipped;
  final String? error;
  int get expected => row.action.bytes;
  bool get done => skipped == null && error == null;
}

class RunReport {
  const RunReport({
    required this.freeBefore,
    required this.freeAfter,
    required this.rows,
    required this.dryRun,
    this.emptied = false,
    this.historyProblem,
    this.gap,
  });

  final int freeBefore, freeAfter;
  final List<RowResult> rows;
  final bool dryRun;

  /// What it put in the Trash was removed from there at the end.
  final bool emptied;
  final String? historyProblem, gap;
}

/// Carries out the selected rows of an approved plan. Everything is checked again right
/// before it is touched; a refusal skips the row and the run goes on.
class Executor {
  Executor({
    required this.guard,
    required this.disk,
    required this.runner,
    required this.platform,
    required this.store,
    required this.home,
    this.clock = DateTime.now,
  });

  final Guard guard;
  final DiskReader disk;
  final ProcessRunner runner;
  final PlatformServices platform;
  final Store store;
  final String home;
  final DateTime Function() clock;

  OpenFiles? _open;
  final _openAge = Stopwatch();
  String? _historyProblem;

  Future<RunReport> run(
    Plan plan, {
    bool dryRun = false,
    void Function(int done, int total, String title)? onProgress,
  }) async {
    final before = await platform.volumeFacts(home);
    final snapshots = await _snapshots();
    final rows = _ordered(plan);
    final results = <RowResult>[];
    final moved = <(int?, HistoryEntry, PlanRow)>[];

    for (final (i, row) in rows.indexed) {
      onProgress?.call(i, rows.length, row.item.item.title);
      String? refusal;
      try {
        refusal = await _refusal(row);
      } on Object catch (e) {
        refusal = 'it could not be checked: $e';
      }
      results.add(
        refusal != null
            ? RowResult(row, skipped: refusal)
            : dryRun
            ? RowResult(row)
            : await _remove(row, moved),
      );
    }

    var inTrash = 0;
    if (!dryRun && plan.emptyAtEnd) {
      for (final (id, entry, row) in moved) {
        await _emptyMoved(id, entry, row);
      }
    } else {
      inTrash = [
        for (final r in results)
          if (r.done && r.row.undoable) r.expected,
      ].fold(0, (a, b) => a + b);
    }

    if (!dryRun && !store.retry()) _historyProblem = store.notSaved;
    final after = await platform.volumeFacts(home);
    return RunReport(
      freeBefore: before.free,
      freeAfter: after.free,
      rows: results,
      dryRun: dryRun,
      emptied: !dryRun && plan.emptyAtEnd,
      historyProblem: _historyProblem,
      gap: dryRun
          ? null
          : explainGap(
              expected: [
                for (final r in results)
                  if (r.done) r.expected,
              ].fold(0, (a, b) => a + b),
              measured: after.free - before.free,
              inTrash: inTrash,
              snapshots: snapshots,
              purgeableGrowth: after.purgeable - before.purgeable,
            ),
    );
  }

  /// The Trash first, so that what this run moves there stays; then by tier, biggest first.
  static List<PlanRow> _ordered(Plan plan) {
    int group(PlanRow r) => r.action.method == Method.emptyTrash ? -1 : r.item.verdict.tier.index;
    return plan.selected.toList()..sort((a, b) {
      final byGroup = group(a).compareTo(group(b));
      return byGroup != 0 ? byGroup : b.action.bytes.compareTo(a.action.bytes);
    });
  }

  Future<int> _snapshots() async {
    final r = await runner.run('tmutil', ['listlocalsnapshots', '/']);
    return r.ok ? 'com.apple.'.allMatches(r.stdout).length : 0;
  }

  Future<OpenFiles> _openFiles() async {
    if (_open == null || _openAge.elapsed > const Duration(seconds: 20)) {
      _open = await OpenFiles.snapshot(runner);
      _openAge
        ..reset()
        ..start();
    }
    return _open!;
  }

  static Future<({int bytes, DateTime? newest, bool mounted})> _measure(String path) =>
      Isolate.run(() => measureTree(BulkDiskReader(), path));

  /// Why [row] must not be carried out now; null when it may.
  Future<String?> _refusal(PlanRow row) async {
    final item = row.item.item;
    final method = row.action.method;
    final present = <String>[];
    DateTime? newest;
    for (final path in row.action.paths) {
      final decision = guard.check(path, method);
      if (!decision.allowed) return decision.reason;

      final entry = disk.stat(path);
      if (entry == null) continue; // already gone
      present.add(path);

      // The folders above may have become links to somewhere else.
      final cut = path.lastIndexOf('/');
      final above = path.substring(0, cut);
      final parent = Directory(above).resolveSymbolicLinksSync();
      final real = guard.check('$parent${path.substring(cut)}', method);
      if (!real.allowed) return real.reason;
      if (disk.stat(parent)?.device != entry.device) return 'another disk is mounted there';

      final measured = await _measure(path);
      if (measured.newest case final t? when newest == null || t.isAfter(newest)) newest = t;
      if (method == Method.worktree && measured.mounted) return 'another disk is mounted in it';
      final planned = row.prints[path];
      final now = Fingerprint.of(disk, path, measured.bytes);
      if (planned == null || now == null) return 'changed since the plan';
      final change = planned.changedSince(now);
      if (change != null) return change;
    }
    if (present.isEmpty) return null;

    // What made it safe must still hold.
    final when = item.tier.when[row.item.verdict.tier];
    if (when != null && newest != null) {
      final age = clock().difference(newest);
      if (when.unchangedHours case final h? when age.inHours < h)
        return 'something in it changed in the last $h hours';
      if (when.unusedDays case final d? when age.inDays < d)
        return 'something in it changed in the last $d days';
    }

    final open = await _openFiles();
    if (!open.complete && row.item.verdict.tier != Tier.t2)
      return 'could not check whether it is in use';
    for (final path in present) {
      final holder = open.holderOf(path);
      if (holder != null) return 'in use by $holder';
    }
    final held = item.held;
    if (held.processName != null && open.processMatches(held.processName!, held.argsContain))
      return 'it is running';
    // One that ran during the scan was named in the verdict already.
    if (held.ownerRunning && item.ownerRunningName == null) {
      final app = runningOwner(item.ownerName, await platform.runningApps());
      if (app != null) return 'quit ${app.name} first';
    }
    for (final path in item.paths) {
      for (final lock in held.lockFiles) {
        if (disk.stat('$path/$lock') != null) return 'it is running';
      }
    }

    final main = item.worktreeOf;
    if (main != null) {
      final why = await _copyRefusal(main, present.single, method);
      if (why != null) return why;
    }
    if (main != null || item.checkGit || !item.cls.replaceable) {
      for (final path in present) {
        for (final repo in await findRepos(disk, path)) {
          if (main != null && repo == path) continue; // checked as a copy
          final state = await gitState(runner, repo);
          if (!state.clean) return 'it holds unpushed work: ${state.reason}';
        }
      }
    }
    return null;
  }

  /// Why the copy of [main] at [path] must stay. Its branch is safe in the project.
  Future<String?> _copyRefusal(String main, String path, Method method) async {
    final tree = (await linkedWorktrees(runner, main)).where((t) => t.path == path).firstOrNull;
    if (tree == null) return 'it is no longer a copy that git knows';
    final state = await worktreeState(runner, main, tree);
    if (state.refusal != null) return state.refusal;
    return state.own.isNotEmpty && method != Method.trash
        ? 'files in it exist nowhere else: ${state.own.join(', ')}'
        : null;
  }

  int? _save(int? id, HistoryEntry entry) {
    if (id == null) {
      id = store.addHistory(entry);
      if (id == null) _historyProblem = store.lastProblem;
    } else if (!store.updateHistory(id, entry)) {
      _historyProblem = store.lastProblem;
    }
    return id;
  }

  Future<RowResult> _remove(PlanRow row, List<(int?, HistoryEntry, PlanRow)> moved) async {
    final item = row.item.item;
    final before = (await platform.volumeFacts(home)).free;
    var entry = HistoryEntry(
      time: clock(),
      title: item.title,
      reason: row.item.verdict.reason,
      method: row.action.method,
      paths: row.action.paths,
      expected: row.action.bytes,
      freed: 0,
      restore: item.restore.text,
    );
    store.retry(); // there may be room by now
    // Written before the first path and after each: a crash must not lose the way back.
    var id = _save(null, entry);
    final problems = <String>[];
    for (final path in row.action.paths) {
      if (disk.stat(path) == null) continue;
      try {
        if (row.action.method == Method.trash) {
          final r = await platform.trash(path);
          if (r.error != null) problems.add(r.error!);
          if (r.location != null) {
            entry = entry.copyWith(trashed: {...entry.trashed, path: r.location!});
            id = _save(id, entry);
          }
        } else if (row.action.method == Method.worktree) {
          // Without --force: git looks once more, and refuses when there is work in it.
          final r = await runner.run(
            'git',
            ['worktree', 'remove', path],
            cwd: item.worktreeOf,
            limit: const Duration(minutes: 10),
          );
          if (!r.ok) problems.add('git did not remove it: ${r.stderr.trim().split('\n').first}');
        } else {
          final contentsOnly = row.action.method != Method.delete;
          final keep = row.action.keep;
          final r = await _removeTree(path, contentsOnly, keep);
          if (r.failed.isNotEmpty) problems.add(_couldNot(r.failed));
        }
      } on Object catch (e) {
        problems.add('$e');
      }
    }
    final freed = (await platform.volumeFacts(home)).free - before;
    final error = problems.isEmpty ? null : problems.join('; ');
    entry = entry.copyWith(freed: freed < 0 ? 0 : freed, error: error);
    id = _save(id, entry);
    if (entry.trashed.isNotEmpty) moved.add((id, entry, row));
    return RowResult(row, freed: entry.freed, error: error);
  }

  static Future<RemoveOutcome> _removeTree(String path, bool contentsOnly, List<String> keep) =>
      Isolate.run(() => removeTree(path, contentsOnly: contentsOnly, keep: keep));

  static String _couldNot(List<String> failed) => failed.length == 1
      ? 'could not remove ${failed.single}'
      : 'could not remove ${failed.length} things, the first is ${failed.first}';

  /// Removes from the Trash what one row put there, by where it was put.
  Future<void> _emptyMoved(int? id, HistoryEntry entry, PlanRow row) async {
    final left = {...entry.trashed};
    final problems = <String>[];
    for (final MapEntry(key: path, value: place) in entry.trashed.entries) {
      final now = disk.stat(place);
      if (!guard.isTrashEntry(place) || now?.inode != row.prints[path]?.inode) continue;
      final r = await _removeTree(place, false, const []);
      r.failed.isEmpty ? left.remove(path) : problems.add(_couldNot(r.failed));
    }
    _save(id, entry.copyWith(trashed: left, error: problems.isEmpty ? null : problems.join('; ')));
  }
}
