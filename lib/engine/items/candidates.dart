import '../format.dart';
import 'item.dart';
import 'places.dart';
import '../kb/rule.dart';
import '../scan/tree.dart';
import 'claims.dart';
import 'recogniser.dart';

/// Things no rule knows that are big enough to be worth a verdict (design §11.6).
List<Item> findCandidates(RecogniserInput input, Claims claims) => _Finder(input, claims).run();

class _Finder {
  _Finder(this.input, this.claims);

  final RecogniserInput input;
  final Claims claims;
  final _found = <Item>[];

  /// Folders with a project, or something protected, somewhere below them.
  final _containers = Set<DirNode>.identity();

  List<Item> run() {
    for (final p in claims.projects) {
      _markAbove(p);
    }
    final home = input.scan.find(input.paths.home);
    if (home != null) _findProtected(home, input.paths.home);
    for (final r in input.scan.roots) {
      _walk(r, r.name, isRoot: true);
    }
    return _found;
  }

  void _markAbove(DirNode n) {
    var at = n.parent;
    while (at != null && _containers.add(at)) {
      at = at.parent;
    }
  }

  void _findProtected(DirNode n, String path) {
    for (final c in n.children) {
      final p = '$path/${c.name}';
      if (_isProtected(p)) _markAbove(c);
      _findProtected(c, p);
    }
  }

  bool _isProtected(String path) => !input.guard.check(path, Method.delete).allowed;

  void _walk(DirNode node, String path, {bool isRoot = false}) {
    final free = claims.unclaimed(node);
    if (free < input.candidateBytes) return;
    final main = isRoot || input.guard.isContainer(path);
    if (!main && path.startsWith('${input.paths.home}/') && _isProtected(path)) {
      _add(path, node.name, free, node: node); // named and sized, never looked into
      return;
    }
    if (!main && node.markers.contains('.git')) {
      _add(path, node.name, free, node: node, repo: true);
      return;
    }
    if (main || node.repoBelow || _containers.contains(node)) {
      for (final c in node.children) {
        _walk(c, '$path/${c.name}');
      }
      for (final f in node.bigFiles) {
        if (f.bytes >= input.candidateBytes && !claims.hasFile(f))
          _add('$path/${f.name}', f.name, f.bytes, parent: node, file: f);
      }
      return;
    }
    if (!node.name.endsWith('.app')) {
      for (final c in node.children) {
        if (claims.unclaimed(c) * 10 >= free * 8) return _walk(c, '$path/${c.name}');
      }
    }
    _add(path, node.name, free, node: node);
  }

  void _add(
    String path,
    String name,
    int bytes, {
    DirNode? node,
    DirNode? parent,
    BigFile? file,
    bool repo = false,
  }) {
    final synced = input.guard.isCloud(path);
    final place = placeOf(path, input.paths.home, folder: node != null);
    final allowed = !repo && place.refusal == null && input.guard.check(path, Method.trash).allowed;
    final action = allowed
        ? resolveAction(
            input,
            claims,
            const ActionSpec(id: 'trash', label: 'Move it to the Trash', method: Method.trash),
            [path],
            const {},
            bytes,
          )
        : null;
    final changed = node?.newest ?? file!.modified;
    final (biggest, opened) = node == null ? (null, file!.opened) : _biggest(node);
    _found.add(
      Item(
        id: 'candidate:${input.short(path)}',
        ruleId: 'candidate',
        title: place.title,
        category: place.category,
        ownerName: place.owner,
        what: place.what,
        consequence: synced
            ? 'It is synced: removing it here would remove it on every device.'
            : repo
            ? 'It is a git repository, so it is never offered.'
            : place.consequence,
        cls: input.guard.isPersonalArea(path) || synced ? ItemClass.personal : ItemClass.unknown,
        paths: [path],
        bytes: bytes,
        actions: [?action],
        restore: const RestoreInfo('Restore it from the Trash.', minutes: 1, dataLost: true),
        tier: TierRule(action == null ? Tier.notOffered : Tier.t2),
        lastUsed: opened != null && opened.isAfter(changed) ? opened : changed,
        candidate: true,
        refusal: place.refusal,
        evidence: [
          Evidence('It is here: ${input.short(path)}', 'the scan'),
          if (node != null) Evidence('It holds ${node.fileCount} files', 'the scan'),
          if (biggest != null)
            Evidence('The largest is ${biggest.name}, ${formatBytes(biggest.bytes)}', 'the scan'),
          Evidence('Last changed ${formatAge(changed, input.now)}', 'file dates'),
          if (opened != null)
            Evidence('Last opened ${formatAge(opened, input.now)}', 'dates of its larger files'),
        ],
      ),
    );
  }

  /// The biggest file below [node], and when any of the larger ones was last opened.
  static (BigFile?, DateTime?) _biggest(DirNode node) {
    BigFile? best;
    DateTime? opened;
    final stack = [node];
    while (stack.isNotEmpty) {
      final n = stack.removeLast();
      for (final f in n.bigFiles) {
        if (best == null || f.bytes > best.bytes) best = f;
        if (f.opened case final at? when opened == null || at.isAfter(opened)) opened = at;
      }
      stack.addAll(n.children);
    }
    return (best, opened);
  }
}
