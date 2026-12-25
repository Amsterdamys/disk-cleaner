import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/kb.dart';

void main() {
  test('temp folders, also when the entry is a file', () async {
    const t = '/private/var/folders/xx/yy';
    final m = await matchAll(
      FakeDisk()
        ..file('/private/tmp/build-1/x', 5 * mb)
        ..file('/private/tmp/film.mov', 5 * mb)
        ..file('$t/T/work/x', 5 * mb)
        ..file('$t/C/com.example.app/x', 5 * mb)
        ..file('/private/var/folders/other/one/T/work/x', 5 * mb),
    );
    expect(
      m['tmp.private'],
      unorderedEquals(['/private/tmp/build-1', '/private/tmp/film.mov', '$t/T/work']),
    );
    expect(m['tmp.usercache'], ['$t/C/com.example.app']);
    expect(m, hasLength(2));
  });

  test('temp entries go only when they are ours and quiet for a day', () {
    final r = rule('tmp.private');
    expect(r.tier.base, Tier.notOffered);
    final when = r.tier.when[Tier.t0]!;
    expect([when.unchangedHours, when.ownedByUser], [24, true]);
    expect(r.checkGit, isTrue);
    expect(rule('tmp.usercache').held.ownerRunning, isTrue);
  });

  test('system caches of macOS itself are your call', () async {
    const c = '/private/var/folders/xx/yy/C';
    final m = await matchAll(FakeDisk()..file('$c/com.apple.metal/x', 5 * mb));
    expect(m.keys, unorderedEquals(['tmp.usercache', 'tmp.usercache.macos']));
    expect(rule('tmp.usercache.macos').tier.base, Tier.t2);
    expect(
      rule('tmp.usercache.macos').patterns.single.literalLength,
      greaterThan(rule('tmp.usercache').patterns.single.literalLength),
    );
  });

  test('crash reports and core dumps', () async {
    final m = await matchAll(
      FakeDisk()
        ..file('/h/Library/Logs/DiagnosticReports/a.ips', 5 * mb)
        ..file('/cores/core.12', 5 * mb),
    );
    expect(m, {
      'crash.reports': ['/h/Library/Logs/DiagnosticReports'],
      'crash.cores': ['/cores/core.12'],
    });
  });
}
