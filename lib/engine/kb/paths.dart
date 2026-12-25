import '../platform/process_runner.dart';

/// Where this user's things are.
class UserPaths {
  const UserPaths({
    required this.home,
    required this.temp,
    required this.cache,
    required this.uid,
    required this.variables,
  });

  final String home;

  /// The user's own folders under `/private/var/folders`; empty when unknown.
  final String temp, cache;
  final int uid;

  /// The values of `~` and `$NAME` in rule paths.
  final Map<String, String> variables;
}

Future<UserPaths> resolveUserPaths(ProcessRunner run, Map<String, String> env) async {
  final home = env['HOME']!;

  Future<String> folder(String name) async {
    final r = await run.run('getconf', [name]);
    var path = r.ok ? r.stdout.trim() : '';
    while (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return path.startsWith('/var/') ? '/private$path' : path;
  }

  // A cache a tool points at is believed only when it is a folder inside the home folder.
  String inHome(String? answer, String usual) =>
      answer != null && answer.startsWith('$home/') && !answer.contains('/../') ? answer : usual;

  final (id, temp, cache, go, pnpm) = await (
    run.run('id', ['-u']),
    folder('DARWIN_USER_TEMP_DIR'),
    folder('DARWIN_USER_CACHE_DIR'),
    run.run('go', ['env', 'GOMODCACHE', 'GOCACHE']),
    run.run('pnpm', ['store', 'path']),
  ).wait;
  final goLines = go.ok ? go.stdout.trim().split('\n') : const <String>[];
  return UserPaths(
    home: home,
    temp: temp,
    cache: cache,
    uid: int.tryParse(id.stdout.trim()) ?? -1,
    variables: {
      '~': home,
      r'$TMP': temp,
      r'$CACHE': cache,
      r'$GOMODCACHE': inHome(goLines.elementAtOrNull(0), '$home/go/pkg/mod'),
      r'$GOCACHE': inHome(goLines.elementAtOrNull(1), '$home/Library/Caches/go-build'),
      r'$PNPM_STORE': inHome(pnpm.ok ? pnpm.stdout.trim() : null, '$home/Library/pnpm/store'),
    },
  );
}
