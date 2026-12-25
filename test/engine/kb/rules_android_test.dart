import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/kb.dart';

void main() {
  test('an emulator device', () async {
    final m = await matchAll(
      FakeDisk()
        ..file('/h/.android/avd/phone.avd/userdata-qemu.img.qcow2', 4 * gb)
        ..file('/h/.android/avd/phone.ini', 100)
        ..file('/h/.android/cache/x', 5 * mb),
    );
    expect(m, {
      'android.avd': ['/h/.android/avd/phone.avd'],
    });
    final r = rule('android.avd');
    expect(r.actions.map((a) => a.method), everyElement(Method.trash));
    expect(r.actions.first.paths, ['userdata-qemu.img*', 'snapshots', 'cache.img*']);
    expect(r.actions.last.paths, ['.', '../{name}.ini']);
    expect(r.tier.base, Tier.t2);
    expect(r.tier.when[Tier.t1]!.unusedDays, 90);
    expect(r.restore.dataLost, isTrue);
    // multiinstance.lock stays behind when the emulator has stopped.
    expect(r.held.lockFiles, ['hardware-qemu.ini.lock']);
  });
}
