import '../disk/disk_reader.dart';
import '../disk/entry.dart';
import '../disk/size.dart';
import '../evidence/usage.dart';
import '../format.dart';
import '../guard/guard.dart';
import '../kb/path_pattern.dart';
import '../kb/paths.dart';
import '../kb/rule.dart';
import '../platform/process_runner.dart';
import '../scan/tree.dart';
import 'candidates.dart';
import 'claims.dart';
import 'item.dart';
import 'projects.dart';
import 'special_items.dart';

class RecogniserInput {
  const RecogniserInput({
    required this.scan,
    required this.rules,
    required this.disk,
    required this.guard,
    required this.apps,
    required this.run,
    required this.now,
    required this.paths,
    this.staleDays = 90,
    this.candidateBytes = 500000000,
    this.onCheck,
  });

  final ScanResult scan;
  final RuleSet rules;
  final DiskReader disk;
  final Guard guard;
  final List<RunningApp> apps;
  final ProcessRunner run;
  final DateTime now;
  final UserPaths paths;
  final int staleDays, candidateBytes;

  /// Told how much of the checking is done, 0 to 1.
  final void Function(double share)? onCheck;

  String short(String path) =>
      path.startsWith('${paths.home}/') ? '~${path.substring(paths.home.length)}' : path;
}

/// One thing in the tree that wants to become an item, or a part of one.
class Claim {
  Claim(this.match, this.specificity, this.build);

  final PathMatch match;

  /// Decides between two claims on the same path.
  final int specificity;

  /// Called deepest first, with the bytes nothing deeper took.
  final void Function(int bytes) build;

  int get depth => '/'.allMatches(match.path).length;
}

/// Turns the tree into things with a name. No two items share bytes. Biggest first.
Future<List<Item>> recognise(RecogniserInput input) async {
  final claims = Claims();
  final items = <Item>[];
  final byRule = _ruleClaims(input, claims, items).toList();
  final wanted = <Claim>[
    ...byRule,
    ...cacheClaims(input, claims, items),
    ...await projectClaims(input, claims, items, {for (final c in byRule) ?c.match.node}),
  ];
  final best = <String, Claim>{};
  for (final c in wanted) {
    final other = best[c.match.path];
    if (other == null || c.specificity > other.specificity) best[c.match.path] = c;
  }
  final ordered = best.values.toList()..sort((a, b) => b.depth.compareTo(a.depth));
  for (final c in ordered) {
    final m = c.match;
    final bytes = m.node != null
        ? claims.takeFolder(m.node!, m.path)
        : claims.takeFile(m.folder, m.file!, m.path);
    if (bytes > 0) c.build(bytes);
  }
  for (final finish in claims.atEnd) {
    finish();
  }
  items.addAll(trashItems(input, claims));
  items.addAll(findCandidates(input, claims));
  items.sort((a, b) => b.bytes.compareTo(a.bytes));
  return items;
}

Iterable<Claim> _ruleClaims(RecogniserInput input, Claims claims, List<Item> items) sync* {
  for (final rule in input.rules.rules) {
    final parts = <(PathMatch, int)>[];
    if (rule.groupAll) claims.atEnd.add(() => _finishGroup(input, claims, items, rule, parts));
    for (final pattern in rule.patterns) {
      for (final m in pattern.matches(input.scan)) {
        if (rule.foldersOnly && m.node == null) continue;
        if (m.bytes < rule.minBytes) continue;
        if (rule.contains != null && input.disk.stat('${m.path}/${rule.contains}') == null)
          continue;
        yield Claim(m, pattern.literalLength, (bytes) {
          if (rule.groupAll) {
            parts.add((m, bytes));
          } else {
            items.add(_itemOf(input, claims, rule, [(m, bytes)]));
          }
        });
      }
    }
  }
}

void _finishGroup(
  RecogniserInput input,
  Claims claims,
  List<Item> items,
  Rule rule,
  List<(PathMatch, int)> parts,
) {
  if (parts.isEmpty) return;
  // In the order the rule lists its places.
  final order = [
    for (final p in rule.patterns)
      for (final m in p.matches(input.scan)) m.path,
  ];
  parts.sort((a, b) => order.indexOf(a.$1.path).compareTo(order.indexOf(b.$1.path)));
  items.add(_itemOf(input, claims, rule, parts));
}

Item _itemOf(RecogniserInput input, Claims claims, Rule rule, List<(PathMatch, int)> parts) {
  final disk = input.disk;
  final first = parts.first.$1;
  final names = first.names.map((k, v) => MapEntry(k, _readable(v, input.paths.home)));
  final paths = [for (final (m, _) in parts) m.path];
  final also = [
    for (final a in rule.also)
      if (fillNames(a, first.names) case final p when disk.stat(p) != null) p,
  ];
  final bytes =
      parts.fold<int>(0, (s, p) => s + p.$2) + also.fold<int>(0, (s, p) => s + sizeOf(disk, p));

  DateTime? newest;
  for (final (m, _) in parts) {
    final t = m.node?.newest ?? m.file!.modified;
    if (newest == null || t.isAfter(newest)) newest = t;
  }
  final locks = [
    for (final path in paths)
      for (final l in rule.held.lockFiles)
        if (disk.stat('$path/$l') != null) l,
  ];
  final ownerName = fillNames(rule.ownerName, first.names);
  return Item(
    id: '${rule.id}:${input.short(paths.first)}',
    ruleId: rule.id,
    title: fillNames(rule.title, names),
    category: rule.category,
    ownerName: ownerName,
    what: fillNames(rule.what, names),
    consequence: fillNames(rule.consequence, names),
    cls: rule.cls,
    paths: paths,
    bytes: bytes,
    actions: [
      for (final spec in rule.actions)
        ?resolveAction(input, claims, spec, paths, first.names, bytes),
    ],
    restore: RestoreInfo(
      fillNames(rule.restore.text, names),
      minutes: rule.restore.minutes,
      dataLost: rule.restore.dataLost,
    ),
    tier: rule.tier,
    lastUsed: newest,
    held: HeldBy(
      lockFiles: rule.held.lockFiles,
      processName: rule.held.processName,
      argsContain: rule.held.argsContain == null
          ? null
          : fillNames(rule.held.argsContain!, first.names),
      ownerRunning: rule.held.ownerRunning,
    ),
    lockFile: locks.firstOrNull,
    checkGit: rule.checkGit,
    ownedByUser: paths.every((p) => disk.stat(p)?.owner == input.paths.uid),
    ownerRunningName: rule.held.ownerRunning ? runningOwner(ownerName, input.apps)?.name : null,
    evidence: [
      Evidence(
        'Recognised by where it is: ${input.short(paths.first)}',
        'built-in rule ${rule.id}',
      ),
      if (newest != null) Evidence('Last changed ${formatAge(newest, input.now)}', 'file dates'),
      if (locks.isNotEmpty) Evidence('A lock file is there: ${locks.first}', 'its folder'),
    ],
  );
}

/// Claude Code names a project folder after its path, with dashes.
String _readable(String name, String home) {
  final homeName = home.replaceAll('/', '-');
  if (name == homeName) return 'home folder';
  final prefix = '$homeName-';
  return name.startsWith(prefix) ? name.substring(prefix.length) : name;
}

/// Finds the real paths of an action. Null when there is nothing to remove.
ItemAction? resolveAction(
  RecogniserInput input,
  Claims claims,
  ActionSpec spec,
  List<String> itemPaths,
  Map<String, String> names,
  int itemBytes,
) {
  final targets = <String>{};
  for (final base in itemPaths) {
    for (final p in spec.paths) {
      targets.addAll(_expand(input.disk, base, fillNames(p, names)));
    }
  }
  final paths = <String>[];
  var split = false;
  for (final t in targets) {
    final parts = _carve(input.disk, claims, t, spec.keep);
    if (parts.length != 1 || parts.single != t) split = true;
    paths.addAll(parts);
  }
  if (paths.isEmpty) return null;
  final whole = !split && spec.paths.contains('.');
  return ItemAction(
    id: spec.id,
    label: spec.label,
    // The entries themselves go once the folder could not be taken as one.
    method: split && spec.method == Method.deleteContents ? Method.delete : spec.method,
    paths: paths,
    keep: spec.keep,
    sizes: measured(input, paths),
    bytes: whole ? itemBytes : paths.fold(0, (s, p) => s + _bytesAt(input, p)),
  );
}

Map<String, int> measured(RecogniserInput input, List<String> paths) => {
  for (final p in paths) p: ?input.scan.find(p)?.measured,
};

int _bytesAt(RecogniserInput input, String path) =>
    input.scan.find(path)?.bytes ?? sizeOf(input.disk, path);

Iterable<String> _expand(DiskReader disk, String base, String relative) {
  if (relative == '.') return [base];
  var folder = base;
  final parts = relative.split('/');
  for (final part in parts.take(parts.length - 1)) {
    folder = part == '..' ? folder.substring(0, folder.lastIndexOf('/')) : '$folder/$part';
  }
  if (!parts.last.contains('*')) {
    final path = '$folder/${parts.last}';
    return disk.stat(path) == null ? const [] : [path];
  }
  return [
    for (final e in disk.list(folder).entries)
      if (nameMatches(parts.last, e.name)) '$folder/${e.name}',
  ];
}

/// [path] alone when it may go as a whole; else what is left of it without the things
/// that belong to other items or have a name that is kept.
List<String> _carve(DiskReader disk, Claims claims, String path, List<String> keep) {
  final stay = {...claims.inside(path), if (keep.isNotEmpty) ..._kept(disk, path, keep, 3)};
  List<String> without(String at) {
    if (stay.contains(at) || keep.contains(at.substring(at.lastIndexOf('/') + 1))) return const [];
    if (!stay.any((s) => s.startsWith('$at/'))) return [at];
    return [for (final e in disk.list(at).entries) ...without('$at/${e.name}')];
  }

  return without(path);
}

Iterable<String> _kept(DiskReader disk, String path, List<String> keep, int depth) sync* {
  if (disk.stat(path)?.type != EntryType.dir) return;
  for (final e in disk.list(path).entries) {
    final p = '$path/${e.name}';
    if (keep.contains(e.name)) {
      yield p;
    } else if (depth > 1 && e.type == EntryType.dir) {
      yield* _kept(disk, p, keep, depth - 1);
    }
  }
}
