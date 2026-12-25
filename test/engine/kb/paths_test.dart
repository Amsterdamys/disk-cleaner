import 'package:disk_cleaner/engine/kb/paths.dart';
import 'package:disk_cleaner/engine/platform/process_runner.dart';
import 'package:flutter_test/flutter_test.dart';

RunResult out(String s) => RunResult(stdout: s);

void main() {
  FakeProcessRunner base() => FakeProcessRunner()
    ..on('id', ['-u'], out('502\n'))
    ..on('getconf', ['DARWIN_USER_TEMP_DIR'], out('/var/folders/ab/cd/T/\n'))
    ..on('getconf', ['DARWIN_USER_CACHE_DIR'], out('/var/folders/ab/cd/C/\n'));

  test('/var/folders becomes /private/var/folders', () async {
    final p = await resolveUserPaths(base(), {'HOME': '/Users/me'});
    expect(
      [p.home, p.uid, p.temp, p.cache],
      ['/Users/me', 502, '/private/var/folders/ab/cd/T', '/private/var/folders/ab/cd/C'],
    );
    expect(p.variables['~'], '/Users/me');
    expect(p.variables[r'$TMP'], p.temp);
  });

  test('without the tools, the usual places', () async {
    final p = await resolveUserPaths(base(), {'HOME': '/Users/me'});
    expect(p.variables[r'$GOMODCACHE'], '/Users/me/go/pkg/mod');
    expect(p.variables[r'$GOCACHE'], '/Users/me/Library/Caches/go-build');
    expect(p.variables[r'$PNPM_STORE'], '/Users/me/Library/pnpm/store');
  });

  test('the tools say where their caches are', () async {
    final run = base()
      ..on('go', ['env', 'GOMODCACHE', 'GOCACHE'], out('/Users/me/gm\n/Users/me/gc\n'))
      ..on('pnpm', ['store', 'path'], out('/Users/me/ps/v10\n'));
    final p = await resolveUserPaths(run, {'HOME': '/Users/me'});
    expect(p.variables[r'$GOMODCACHE'], '/Users/me/gm');
    expect(p.variables[r'$GOCACHE'], '/Users/me/gc');
    expect(p.variables[r'$PNPM_STORE'], '/Users/me/ps/v10');
  });

  test('an answer outside the home folder, or the home folder itself, is not believed', () async {
    final run = base()
      ..on('go', ['env', 'GOMODCACHE', 'GOCACHE'], out('/\n/Users/me\n'))
      ..on('pnpm', ['store', 'path'], out('warning: something\n'));
    final p = await resolveUserPaths(run, {'HOME': '/Users/me'});
    expect(p.variables[r'$GOMODCACHE'], '/Users/me/go/pkg/mod');
    expect(p.variables[r'$GOCACHE'], '/Users/me/Library/Caches/go-build');
    expect(p.variables[r'$PNPM_STORE'], '/Users/me/Library/pnpm/store');
  });
}
