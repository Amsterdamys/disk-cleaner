import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/kb/path_pattern.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/kb.dart';

void main() {
  Future<Map<String, Map<String, String>>> match(
    String pattern,
    FakeDisk d, {
    Map<String, String> variables = testVariables,
  }) async => {
    for (final m in PathPattern(pattern, variables).matches(await scanFake(d))) m.path: m.names,
  };

  test('captures a name', () async {
    final d = FakeDisk()
      ..file('/h/.android/avd/phone.avd/data', 5 * mb)
      ..file('/h/.android/avd/other/data', 5 * mb);
    expect(await match('~/.android/avd/{name}.avd', d), {
      '/h/.android/avd/phone.avd': {'name': 'phone'},
    });
  });

  test('star stays in one segment', () async {
    final d = FakeDisk()
      ..file('/h/.claude-work/projects/p/x', 5 * mb)
      ..file('/h/.claude/deep/projects/p/x', 5 * mb);
    expect((await match('~/.claude*/projects/{p}', d)).keys, ['/h/.claude-work/projects/p']);
  });

  test('a list of names', () async {
    final d = FakeDisk()
      ..file('/h/App/Cache/x', 5 * mb)
      ..file('/h/App/Code Cache/x', 5 * mb)
      ..file('/h/App/Data/x', 5 * mb);
    expect(
      (await match('~/App/{Cache,Code Cache}', d)).keys,
      unorderedEquals(['/h/App/Cache', '/h/App/Code Cache']),
    );
  });

  test('characters that mean something elsewhere are plain here', () async {
    final d = FakeDisk()..file('/h/a.b(c)/x', 5 * mb);
    expect(await match('~/a.b(c)', d), hasLength(1));
    expect(await match('~/aXb(c)', d), isEmpty);
  });

  test('finds large files', () async {
    final d = FakeDisk()
      ..file('/h/.codex/logs.sqlite', 5 * mb)
      ..file('/h/.codex/config.toml', 100);
    final m = PathPattern('~/.codex/*.sqlite', testVariables).matches(await scanFake(d)).single;
    expect(m.path, '/h/.codex/logs.sqlite');
    expect(m.file!.bytes, 5 * mb);
    expect(m.node, isNull);
  });

  test('a variable without a value matches nothing', () async {
    final d = FakeDisk()..file('/h/x/y', 5 * mb);
    expect(await match(r'$GOCACHE', d, variables: {'~': '/h', r'$GOCACHE': ''}), isEmpty);
    expect(await match(r'$GOCACHE/{x}', d, variables: {'~': '/h'}), isEmpty);
  });

  test('rejects **', () {
    expect(() => PathPattern('~/a/**/b', testVariables), throwsFormatException);
  });

  test('knows how specific it is', () {
    expect(
      PathPattern('~/Library/Caches/pip', testVariables).literalLength,
      greaterThan(PathPattern('~/Library/Caches/{x}', testVariables).literalLength),
    );
  });
}
