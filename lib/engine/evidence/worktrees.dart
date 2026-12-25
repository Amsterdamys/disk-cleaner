import '../platform/process_runner.dart';

/// An extra copy of a project that git made for working on another branch.
class Worktree {
  const Worktree(this.path, {this.branch, this.locked});
  final String path;

  /// Null when it is on no branch.
  final String? branch;

  /// The reason of a lock, which may be empty; null when it is not locked.
  final String? locked;
}

class WorktreeState {
  const WorktreeState({this.refusal, this.own = const [], this.finished});

  /// Why it must stay; null when nothing would be lost with it.
  final String? refusal;

  /// Files that git ignores and that exist nowhere else, relative to it.
  final List<String> own;

  /// How it is known that the work on it is done; null when it is not known.
  final String? finished;
}

const _limit = Duration(seconds: 40);

/// The copies of [repo] that are there, without the project itself. Empty when git cannot say.
Future<List<Worktree>> linkedWorktrees(ProcessRunner run, String repo) async {
  final r = await run.run('git', ['worktree', 'list', '--porcelain', '-z'], cwd: repo);
  if (!r.ok) return const [];
  final out = <Worktree>[];
  // The first is always the project itself.
  for (final record in r.stdout.split('\u0000\u0000').skip(1)) {
    final f = <String, String>{};
    for (final line in record.split('\u0000').where((l) => l.isNotEmpty)) {
      final cut = line.indexOf(' ');
      f[cut < 0 ? line : line.substring(0, cut)] = cut < 0 ? '' : line.substring(cut + 1);
    }
    final path = f['worktree'];
    if (path == null || f.containsKey('prunable')) continue;
    out.add(
      Worktree(path, branch: f['branch']?.replaceFirst('refs/heads/', ''), locked: f['locked']),
    );
  }
  return out;
}

/// The project that the worktree at [path] belongs to; null when it is none.
Future<String?> mainOfWorktree(ProcessRunner run, String path) async {
  final r = await run.run('git', ['worktree', 'list', '--porcelain', '-z'], cwd: path);
  if (!r.ok || !r.stdout.startsWith('worktree ')) return null;
  return r.stdout.substring(9, r.stdout.indexOf('\u0000'));
}

/// Whether [tree] of the project at [main] can go without losing work. Its commits stay in the
/// project as long as a branch leads to them, so only what is in no commit counts, and commits
/// on no branch. Any doubt keeps it.
Future<WorktreeState> worktreeState(ProcessRunner run, String main, Worktree tree) async {
  Future<RunResult> git(List<String> args) => run.run('git', args, cwd: tree.path, limit: _limit);

  if (tree.locked case final why?)
    return WorktreeState(refusal: 'it is locked in git${why.isEmpty ? '' : ': $why'}');
  final status = await git(['status', '--porcelain=v2', '--branch', '--ignored=matching']);
  if (!status.ok) return const WorktreeState(refusal: 'its git state could not be checked');
  final lines = status.stdout.split('\n').where((l) => l.isNotEmpty);
  final changes = lines.where((l) => l[0] != '#' && l[0] != '!').length;
  if (changes > 0)
    return WorktreeState(
      refusal: changes == 1
          ? '1 change in it is not committed'
          : '$changes changes in it are not committed',
    );

  final modules = await git(['ls-files', '--', '.gitmodules']);
  if (!modules.ok) return const WorktreeState(refusal: 'its git state could not be checked');
  if (modules.stdout.trim().isNotEmpty)
    return const WorktreeState(refusal: 'it holds other repositories (submodules)');

  if (tree.branch == null) {
    final loose = await git([
      'rev-list', '--count', 'HEAD', '--not', '--branches', '--tags', '--remotes', //
    ]);
    if (!loose.ok) return const WorktreeState(refusal: 'its git state could not be checked');
    if (loose.stdout.trim() != '0')
      return const WorktreeState(refusal: 'commits in it are on no branch');
  }

  final own = <String>[];
  for (final l in lines.where((l) => l.startsWith('! '))) {
    final file = _unquote(l.substring(2));
    if (_comesBack(file)) continue;
    // Often it is a copy of the project's own file.
    if (!file.endsWith('/')) {
      final same = await run.run('cmp', ['-s', '$main/$file', '${tree.path}/$file']);
      if (same.ok) continue;
    }
    own.add(file);
  }
  return WorktreeState(own: own, finished: await _finished(git, tree.branch));
}

Future<String?> _finished(Future<RunResult> Function(List<String>) git, String? branch) async {
  if (branch != null) {
    final r = await git(['for-each-ref', '--format=%(upstream:track)', 'refs/heads/$branch']);
    if (r.ok && r.stdout.trim() == '[gone]')
      return 'Its branch was deleted on the server, as is usual after a merge';
  }
  for (final main in const ['origin/HEAD', 'origin/main', 'origin/master']) {
    final r = await git(['merge-base', '--is-ancestor', 'HEAD', main]);
    if (r.ok) return 'Everything committed in it is in the main branch';
  }
  return null;
}

/// Git puts a name with unusual letters in quotes; it is only shown, so that is enough.
String _unquote(String s) =>
    s.length > 1 && s.startsWith('"') && s.endsWith('"') ? s.substring(1, s.length - 1) : s;

const _made = {
  'node_modules', '.next', '.nuxt', '.turbo', '.parcel-cache', 'target', 'Pods', '__pycache__', //
  '.pytest_cache', '.mypy_cache', '.ruff_cache', '.tox', 'build', '.gradle', '.dart_tool',
  '.terraform', 'dist', 'out', 'coverage', 'vendor', '.venv', 'venv', '.DS_Store', '.cache',
  '.flutter-plugins', '.flutter-plugins-dependencies', 'DerivedData', '.eslintcache',
  '.idea', '.phpunit.cache', 'local.properties', 'GeneratedPluginRegistrant.java', 'ephemeral',
};
final _madeName = RegExp(r'\.(log|pyc|o|class|tmp|swp|tsbuildinfo)$|^cover(age)?\..*out$');

/// Whether a tool made it and makes it again.
bool _comesBack(String file) {
  final parts = file.split('/').where((p) => p.isNotEmpty).toList();
  return parts.any(_made.contains) || _madeName.hasMatch(parts.last);
}
