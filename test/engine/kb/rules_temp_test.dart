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
