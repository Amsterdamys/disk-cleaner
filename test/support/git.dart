import 'dart:io';

/// Runs git with no personal or system configuration.
String git(String cwd, List<String> args) {
  final r = Process.runSync(
    '/usr/bin/git',
    ['-c', 'user.name=T', '-c', 'user.email=t@example.com', '-c', 'commit.gpgsign=false', ...args],
    workingDirectory: cwd,
    environment: {'GIT_CONFIG_GLOBAL': '/dev/null', 'GIT_CONFIG_SYSTEM': '/dev/null'},
  );
  if (r.exitCode != 0) throw StateError('git ${args.join(' ')}: ${r.stderr}');
  return r.stdout as String;
}

/// A clone of a local bare repository, committed and pushed.
String pushedRepo(String dir) {
  git(dir, ['init', '-q', '--bare', '-b', 'main', 'server.git']);
  git(dir, ['clone', '-q', 'server.git', 'work']);
  final work = '$dir/work';
  git(work, ['checkout', '-q', '-B', 'main']);
  File('$work/a.txt').writeAsStringSync('one\n');
  File('$work/.gitignore').writeAsStringSync('ignored/\n');
  git(work, ['add', '-A']);
  git(work, ['commit', '-q', '-m', 'one']);
  git(work, ['push', '-q', '-u', 'origin', 'main']);
  return work;
}
