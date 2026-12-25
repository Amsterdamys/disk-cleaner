import '../disk/disk_reader.dart';
import '../disk/entry.dart';
import '../platform/process_runner.dart';

class GitState {
  const GitState.clean() : clean = true, reason = '';
  const GitState.dirty(this.reason) : clean = false;
  final bool clean;
  final String reason;
}

/// Clean only when everything in the repository is also on a server. Any doubt is not clean.
Future<GitState> gitState(ProcessRunner run, String repo) async {
  Future<String?> ask(List<String> args) async {
    final r = await run.run('git', args, cwd: repo);
    return r.ok ? r.stdout : null;
  }

  const unknown = GitState.dirty('its git state could not be checked');
  final status = await ask(['status', '--porcelain=v2', '--branch']);
  if (status == null) return unknown;
  if (status.split('\n').any((l) => l.isNotEmpty && !l.startsWith('#')))
    return const GitState.dirty('uncommitted changes');

  final (stash, remotes, branches, loose) = await (
    ask(['stash', 'list']),
    ask(['remote']),
    ask([
      'for-each-ref',
      '--format=%(refname:short)%09%(upstream)%09%(upstream:track)',
      'refs/heads',
    ]),
    ask(['rev-list', '--count', 'HEAD', '--not', '--branches', '--remotes']),
  ).wait;
  if (stash == null || remotes == null || branches == null || loose == null) return unknown;
  if (stash.trim().isNotEmpty) return const GitState.dirty('stashed changes');
  if (remotes.trim().isEmpty) return const GitState.dirty('it exists only on this Mac');

  var notPushed = 0;
  for (final line in branches.split('\n').where((l) => l.isNotEmpty)) {
    final parts = line.split('\t');
    final track = parts.elementAtOrNull(2) ?? '';
    if (parts.length < 2 || parts[1].isEmpty || track.contains('ahead') || track.contains('gone'))
      notPushed++;
  }
  if (notPushed > 0)
    return GitState.dirty('$notPushed ${notPushed == 1 ? 'branch' : 'branches'} not pushed');
  if (loose.trim() != '0') return const GitState.dirty('commits on no branch, not pushed');
  return const GitState.clean();
}

/// Every repository at or below [path], also nested and bare ones.
Future<List<String>> findRepos(DiskReader disk, String path, {int maxDepth = 30}) async {
  final found = <String>[];
  if (disk.stat(path)?.type != EntryType.dir) return found;
  final stack = [(path, 0)];
  while (stack.isNotEmpty) {
    final (dir, depth) = stack.removeLast();
    final entries = disk.list(dir).entries;
    final names = {for (final e in entries) e.name};
    if (names.contains('.git') || names.containsAll(const ['HEAD', 'objects', 'refs']))
      found.add(dir);
    if (depth == maxDepth) continue;
    for (final e in entries) {
      if (e.type == EntryType.dir && e.name != '.git') stack.add(('$dir/${e.name}', depth + 1));
    }
  }
  return found;
}

/// The folders of [paths] that git ignores and that hold no tracked file.
/// Empty when git cannot tell.
Future<Set<String>> ignoredByGit(ProcessRunner run, String repo, List<String> paths) async {
  if (paths.isEmpty) return {};
  final ignored = await run.run(
    'git',
    ['check-ignore', '--stdin', '-z'],
    cwd: repo,
    input: paths.map((p) => '$p\u0000').join(),
  );
  if (!ignored.ok) return {};
  final out = ignored.stdout.split('\u0000').where((p) => p.isNotEmpty).toSet();
  if (out.isEmpty) return out;
  final tracked = await run.run('git', ['ls-files', '-z', '--full-name', '--', ...out], cwd: repo);
  if (!tracked.ok) return {};
  final files = tracked.stdout.split('\u0000').where((f) => f.isNotEmpty).toList();
  return out.where((p) => !files.any((f) => '$repo/$f/'.startsWith('$p/'))).toSet();
}
