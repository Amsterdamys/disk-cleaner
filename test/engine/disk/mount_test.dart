import 'dart:io';

import 'package:disk_cleaner/engine/disk/bulk_disk_reader.dart';
import 'package:disk_cleaner/engine/disk/size.dart';
import 'package:disk_cleaner/engine/execute/remover.dart';
import 'package:disk_cleaner/engine/scan/scanner.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/temp.dart';

/// Another disk mounted inside a folder must never be counted or removed with it.
void main() {
  late String dir;

  void tool(String name, List<String> args) {
    final r = Process.runSync(name, args);
    expect(r.exitCode, 0, reason: '$name: ${r.stderr}');
  }

  setUp(() {
    dir = tempDir().path;
    writeBytes('$dir/outer/own', 5000000);
    Directory('$dir/outer/share').createSync();
    tool('/usr/bin/hdiutil', [
      'create',
      '-quiet',
      '-size',
      '8m',
      '-fs',
      'HFS+',
      '-volname',
      'T',
      '$dir/t.dmg',
    ]);
    tool('/usr/bin/hdiutil', [
      'attach',
      '-quiet',
      '-nobrowse',
      '-mountpoint',
      '$dir/outer/share',
      '$dir/t.dmg',
    ]);
    addTearDown(() => tool('/usr/bin/hdiutil', ['detach', '-quiet', '-force', '$dir/outer/share']));
    writeBytes('$dir/outer/share/precious', 3000000);
    writeBytes('$dir/outer/share/deep/precious', 1000);
  });

  bool safe() =>
      File('$dir/outer/share/precious').existsSync() &&
      File('$dir/outer/share/deep/precious').existsSync();

  test('it is seen, not counted, and not removed', () async {
    final disk = BulkDiskReader();
    final share = disk.list('$dir/outer').entries.singleWhere((e) => e.name == 'share');
    expect(share.device, disk.stat('$dir/outer/share')!.device);
    expect(share.device, isNot(disk.stat('$dir/outer')!.device));

    expect(sizeOf(disk, '$dir/outer'), inInclusiveRange(5000000, 5100000));
    final scan = await Scanner(BulkDiskReader.new, isolates: 1).scan(['$dir/outer']);
    expect(scan.roots.single.bytes, inInclusiveRange(5000000, 5100000));

    expect(removeTree('$dir/outer/share').failed, ['$dir/outer/share']);
    expect(removeTree('$dir/outer/share', contentsOnly: true).failed, ['$dir/outer/share']);
    expect(safe(), isTrue);
    expect(removeTree('$dir/outer').failed, contains('$dir/outer/share'));
    expect(safe(), isTrue);
    expect(File('$dir/outer/own').existsSync(), isFalse);
  });
}
