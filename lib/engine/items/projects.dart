import '../evidence/git_state.dart';
import '../format.dart';
import '../kb/path_pattern.dart';
import '../kb/rule.dart';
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

  /// Path → what brings it back.
  final found = <String, (DirNode, String)>{};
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
  await Future.wait([
    for (final p in projects)
      if (p.hasRepo && p.found.isNotEmpty) _dropTracked(input, p),
  ]);
  for (final p in projects) {
    claims.projects.add(p.node);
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
