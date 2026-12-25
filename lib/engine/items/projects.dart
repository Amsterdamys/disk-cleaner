import '../disk/entry.dart';
import '../evidence/git_state.dart';
import '../evidence/worktrees.dart';
import '../format.dart';
import '../kb/path_pattern.dart';
import '../kb/rule.dart';
import '../platform/pooled.dart';
import '../scan/tree.dart';
import 'claims.dart';
import 'item.dart';
import 'recogniser.dart';

/// Files that make a folder a project, and the command that rebuilds it.
const _manifests = {
  'package.json': 'npm install',
  'Cargo.toml': 'cargo build',
  'pom.xml': 'mvn install',
  'Podfile': 'pod install',
  'build.gradle': './gradlew build',
  'build.gradle.kts': './gradlew build',
  'pubspec.yaml': 'flutter pub get',
  'pyproject.toml': 'create the environment again',
  'go.mod': 'go mod vendor',
  'composer.json': 'composer install',
  'Gemfile': 'bundle install',
  '*.tf': 'terraform init',
};

/// Folder name → the markers it must sit beside, and what brings it back.
const _buildFolders = <String, Map<String, String>>{
  'node_modules': {'package.json': 'npm install'},
  '.next': {'package.json': 'npm run build'},
  '.nuxt': {'package.json': 'npm run build'},
  '.turbo': {'package.json': 'npm run build'},
  '.parcel-cache': {'package.json': 'npm run build'},
  'target': {'Cargo.toml': 'cargo build', 'pom.xml': 'mvn install'},
  'Pods': {'Podfile': 'pod install'},
  '__pycache__': _python,
  '.pytest_cache': _python,
  '.mypy_cache': _python,
  '.ruff_cache': _python,
  '.tox': _python,
  'build': {
    'build.gradle': './gradlew build',
    'build.gradle.kts': './gradlew build',
    'pubspec.yaml': 'flutter pub get',
  },
  '.gradle': {'build.gradle': './gradlew build', 'build.gradle.kts': './gradlew build'},
  '.dart_tool': {'pubspec.yaml': 'flutter pub get'},
  '.terraform': {'*.tf': 'terraform init'},
};
const _python = {'*.py': 'run it again', 'pyproject.toml': 'run it again'};

/// Often somebody's own code: only when git ignores them.
const _onlyIfIgnored = {'dist', 'out', 'coverage', 'vendor'};

class _Project {
  _Project(this.node, this.path);
  final DirNode node;
  final String path;
  bool get hasRepo => node.markers.contains('.git');

  /// Set when it is an extra copy of another project.
  _Copy? copy;

  /// Path → what brings it back.
  final found = <String, (DirNode, String)>{};
}

/// A git worktree, and the project it belongs to.
class _Copy {
  _Copy(this.main, this.tree, this.state);
  final String main;
  final Worktree tree;
  final WorktreeState state;
}

/// Looks for projects everywhere but in [known]: folders that belong to a rule.
Future<List<Claim>> projectClaims(
  RecogniserInput input,
  Claims claims,
  List<Item> items,
  Set<DirNode> known,
) async {
  final projects = <_Project>[];
  final home = input.scan.find(input.paths.home);
  if (home != null) {
    for (final c in home.children) {
      if (c.name.startsWith('.') || c.name == 'Library') continue;
      _search(input, c, '${input.paths.home}/${c.name}', null, projects, known);
    }
  }

  final out = <Claim>[];
  final copies = await _copies(input, projects);
  final ask = [
    for (final p in projects)
      if (p.hasRepo && p.found.isNotEmpty && (p.copy == null || p.copy!.state.refusal != null)) p,
  ];
  // The first part of the checks is over; asking what git ignores is the rest.
  var done = 0;
  await pooled(ask, (p) async {
    await _dropTracked(input, p);
    input.onCheck?.call(.85 + .15 * ++done / ask.length);
  });
  for (final p in copies) {
    claims.projects.add(p.node);
    out.add(
      Claim(PathMatch.folder(p.node, p.path, const {}), 1, (bytes) {
        items.add(_worktree(input, claims, p, bytes));
      }),
    );
  }
  for (final p in projects) {
    if (p.copy != null && p.copy!.state.refusal == null) continue; // it goes as a whole
    claims.projects.add(p.node);
    if (p.copy == null)
      out.add(
        Claim(PathMatch.folder(p.node, p.path, const {}), 0, (bytes) {
          items.add(_source(input, p, bytes));
        }),
      );
    if (p.found.isEmpty) continue;
    final sizes = <String, int>{};
    claims.atEnd.add(() {
      if (sizes.isNotEmpty) items.add(_build(input, p, sizes));
    });

    for (final MapEntry(key: path, value: (node, _)) in p.found.entries) {
      out.add(
        Claim(PathMatch.folder(node, path, const {}), path.length, (bytes) => sizes[path] = bytes),
      );
    }
  }
  return out;
}

/// Finds the git worktrees of [projects], also those in hidden folders.
Future<List<_Project>> _copies(RecogniserInput input, List<_Project> projects) async {
  final byPath = {for (final p in projects) p.path: p};
  final repos = [
    for (final p in projects)
      if (p.hasRepo) p.path,
  ];
  bool isMain(String path) => input.disk.stat('$path/.git')?.type == EntryType.dir;
  final trees = <String, (String, Worktree)>{};
  Future<void> ask(Iterable<String> paths) => pooled(paths, (repo) async {
    for (final t in await linkedWorktrees(input.run, repo)) {
      trees[t.path] ??= (repo, t);
    }
  });
  await ask(repos.where(isMain));
  // A copy of a project that lies in a hidden folder knows its project too.
  final lone = [
    for (final r in repos)
      if (!isMain(r) && !trees.containsKey(r)) r,
  ];
  for (final r in lone) {
    final main = await mainOfWorktree(input.run, r);
    if (main != null) await ask([main]);
  }

  final found = [
    for (final MapEntry(key: path, value: (main, tree)) in trees.entries)
      if (path.startsWith('${input.paths.home}/') && !input.guard.isContainer(path))
        if (input.scan.find(path) case final node?) (path, main, tree, node),
  ];
  var done = 0;
  return pooled(found, (f) async {
    final (path, main, tree, node) = f;
    final state = await worktreeState(input.run, main, tree);
    input.onCheck?.call(.85 * ++done / found.length);
    return (byPath[path] ?? _Project(node, path))..copy = _Copy(main, tree, state);
  });
}

/// Keeps only what git ignores.
Future<void> _dropTracked(RecogniserInput input, _Project p) async {
  // An environment often holds a .gitignore for itself: then its files are ignored, not it.
  final ask = {
    for (final MapEntry(key: path, value: (node, _)) in p.found.entries)
      path: node.markers.contains('pyvenv.cfg') ? '$path/pyvenv.cfg' : path,
  };
  final ignored = await ignoredByGit(input.run, p.path, ask.values.toList());
  p.found.removeWhere((path, _) => !ignored.contains(ask[path]));
}

void _search(
  RecogniserInput input,
  DirNode node,
  String path,
  _Project? inside,
  List<_Project> projects,
  Set<DirNode> known,
) {
  if (known.contains(node)) return;
  if (node.name.endsWith('.app') || node.name == '.git') return;
  if (node.markers.contains('pyvenv.cfg')) return; // the packages in it are no projects
  var project = inside;
  final repo = node.markers.contains('.git');
  if ((repo || (inside == null && node.markers.any(_manifests.containsKey))) &&
      !input.guard.isContainer(path)) {
    project = _Project(node, path);
    projects.add(project);
  }
  for (final c in node.children) {
    final childPath = '$path/${c.name}';
    final back = project == null ? null : _comesBackBy(node, c, project.hasRepo);
    if (back != null) {
      project!.found[childPath] = (c, back);
    } else {
      _search(input, c, childPath, project, projects, known);
    }
  }
}

/// Python environments as projects name them. One with another name, or outside a project,
/// may be the only record of what was installed in it.
final _environment = RegExp(r'^\.?venv');

/// The command that brings [folder] back, or null when it is not build output.
String? _comesBackBy(DirNode parent, DirNode folder, bool inRepo) {
  final name = folder.name;
  if (folder.markers.contains('pyvenv.cfg'))
    return _environment.hasMatch(name) ? 'create the environment again' : null;
  if (_onlyIfIgnored.contains(name)) {
    if (!inRepo) return null;
    for (final m in _manifests.entries) {
      if (parent.markers.contains(m.key)) return name == 'vendor' ? m.value : 'build it again';
    }
    return null;
  }
  for (final m in (_buildFolders[name] ?? const <String, String>{}).entries) {
    if (parent.markers.contains(m.key)) return m.value;
  }
  return null;
}

DateTime _idleSince(RecogniserInput input, _Project p) {
  var newest = DateTime.fromMillisecondsSinceEpoch(0);
  void see(DateTime? t) {
    if (t != null && t.isAfter(newest)) newest = t;
  }

  for (final e in input.disk.list(p.path).entries) {
    if (e.name != '.DS_Store') see(e.modified);
  }
  see(input.disk.stat('${p.path}/.git/HEAD')?.modified);
  see(input.disk.stat('${p.path}/.git/index')?.modified);
  return newest;
}

Item _build(RecogniserInput input, _Project p, Map<String, int> sizes) {
  final bytes = sizes.values.fold(0, (a, b) => a + b);
  final commands = {for (final path in sizes.keys) p.found[path]!.$2};
  final idle = _idleSince(input, p);
  final paths = sizes.keys.toList();
  return Item(
    id: 'project.build:${input.short(p.path)}',
    ruleId: 'project.build',
    title: '${p.node.name}: dependencies and build output',
    category: 'Project dependencies and build output',
    ownerName: p.node.name,
    what:
        'Folders that tools made for the project “${p.node.name}”: downloaded packages and '
        'results of builds. Your own code is not in them.',
    consequence:
        'Nothing is lost. Before you work on the project again they have to be made again.',
    cls: ItemClass.build,
    paths: paths,
    bytes: bytes,
    actions: [
      ItemAction(
        id: 'delete',
        label: 'Delete them',
        method: Method.delete,
        paths: paths,
        bytes: bytes,
        sizes: measured(input, paths),
      ),
    ],
    restore: RestoreInfo('In the project folder: ${commands.join(', ')}.', minutes: 5),
    tier: TierRule(Tier.t2, {Tier.t0: TierWhen(unusedDays: input.staleDays)}),
    lastUsed: idle,
    checkGit: paths.any((path) => p.found[path]!.$1.repoBelow),
    evidence: [
      Evidence('The project was last changed ${formatAge(idle, input.now)}', 'file dates and git'),
      Evidence('Each folder sits beside the file it is made from', 'built-in rule project.build'),
      if (p.hasRepo) const Evidence('Git ignores all of them', 'git check-ignore'),
    ],
  );
}

Item _worktree(RecogniserInput input, Claims claims, _Project p, int bytes) {
  final _Copy(:main, :tree, :state) = p.copy!;
  final project = main.split('/').last;
  final folder = p.node.name;
  final branch = tree.branch;
  // Its own packages are no reason to keep it: they are claimed only when it stays anyway.
  final refusal =
      state.refusal ?? (claims.inside(p.path).isNotEmpty ? 'another project lies in it' : null);
  final own = state.own;
  final files = [...own.take(3), if (own.length > 3) '${own.length - 3} more'].join(', ');
  final toTrash = own.isNotEmpty;
  return Item(
    id: 'git.worktree:${input.short(p.path)}',
    ruleId: 'git.worktree',
    title: '$project: ${branch ?? folder}',
    category: 'Git worktrees',
    ownerName: project,
    what:
        'An extra copy of your project “$project” that git made for working on '
        '${branch == null ? 'one version of it' : 'the branch “$branch”'}. '
        'The project itself is in another folder.',
    consequence: refusal != null
        ? 'Work in it could be lost, so it is not offered.'
        : toTrash
        ? 'The branch stays in the project. These files are only in this copy: $files. '
              'They go to the Trash with it.'
        : 'Nothing is lost: the branch and everything committed stay in the project.',
    cls: toTrash ? ItemClass.state : ItemClass.build,
    paths: [p.path],
    bytes: bytes,
    actions: [
      if (refusal == null)
        ItemAction(
          id: 'remove',
          label: toTrash ? 'Move the copy to the Trash' : 'Remove the copy',
          method: toTrash ? Method.trash : Method.worktree,
          paths: [p.path],
          bytes: bytes,
          sizes: measured(input, [p.path]),
        ),
    ],
    restore: RestoreInfo(
      'In the project folder: git worktree add "${p.path}" ${branch ?? 'and the commit'}',
      minutes: 1,
    ),
    tier: refusal != null
        ? const TierRule(Tier.notOffered)
        : toTrash
        ? TierRule(
            Tier.t2,
            const {},
            '${state.finished != null ? 'finished' : 'changed ${formatAge(p.node.newest, input.now)}'}, '
            'but only here: $files',
          )
        : TierRule(Tier.t2, {
            Tier.t1: TierWhen(unusedDays: state.finished != null ? 7 : input.staleDays),
          }),
    lastUsed: p.node.newest,
    worktreeOf: main,
    refusal: refusal,
    evidence: [
      Evidence('It belongs to the project ${input.short(main)}', 'git worktree list'),
      if (refusal == null)
        const Evidence('Everything in it is committed, and a branch leads to it', 'git status'),
      if (state.finished != null) Evidence(state.finished!, 'git'),
      if (own.isNotEmpty) Evidence('Only in this copy: ${own.join(', ')}', 'git status'),
      Evidence('Last changed ${formatAge(p.node.newest, input.now)}', 'file dates'),
    ],
  );
}

Item _source(RecogniserInput input, _Project p, int bytes) => Item(
  id: 'project.source:${input.short(p.path)}',
  ruleId: 'project.source',
  title: '${p.node.name}: source and data',
  category: 'Projects',
  ownerName: p.node.name,
  what: 'Your project “${p.node.name}”: code, history and data.',
  consequence: 'It is your own work, so it is never offered.',
  cls: ItemClass.personal,
  paths: [p.path],
  bytes: bytes,
  actions: const [],
  restore: const RestoreInfo('Nothing is removed here.', dataLost: true),
  tier: const TierRule(Tier.notOffered),
  lastUsed: p.node.newest,
  evidence: [
    Evidence(p.hasRepo ? 'It is a git repository' : 'It has a project file', p.markersText),
  ],
);

extension on _Project {
  String get markersText =>
      hasRepo ? 'the folder .git' : node.markers.firstWhere(_manifests.containsKey);
}
