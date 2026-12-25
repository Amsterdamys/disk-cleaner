import 'dart:io';

import 'package:disk_cleaner/engine/disk/bulk_disk_reader.dart';
import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/scan/scanner.dart';
import 'package:disk_cleaner/engine/scan/tree.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/temp.dart';

const mb = 1000000;

Future<ScanResult> scan(FakeDisk d, [List<String> roots = const ['/r']]) =>
    Scanner(() => d, isolates: 0).scan(roots);

/// Everything about a tree, as lines.
List<String> dump(DirNode n) => [
  '${n.path} ${n.bytes} ${n.fileCount} ${n.newest.millisecondsSinceEpoch} ${n.repoBelow} '
      '${n.markers.toList()..sort()} ${n.bigFiles.map((f) => '${f.name}:${f.bytes}').toList()..sort()}',
  for (final c in n.children) ...dump(c),
];

void main() {
  test('totals go up the tree', () async {
    final d = FakeDisk()
      ..file('/r/a/x', 5 * mb)
      ..file('/r/a/b/y', 7 * mb);
    final s = await scan(d);
    expect(s.find('/r/a')!.bytes, 12 * mb);
    expect(s.find('/r/a/b')!.bytes, 7 * mb);
    expect(s.roots.single.bytes, 12 * mb);
    expect(s.roots.single.fileCount, 2);
    expect(s.find('/r/a')!.bigFiles.single.name, 'x');
    expect(s.find('/r/a/b')!.path, '/r/a/b');
    expect(s.find('/elsewhere'), isNull);
  });

  test('a hard link counts once across folders', () async {
    final d = FakeDisk()
      ..file('/r/a/x', 5 * mb, inode: 7)
      ..file('/r/b/x', 5 * mb, inode: 7);
    final s = await scan(d);
    expect(s.roots.single.bytes, 5 * mb);
    expect(s.find('/r/a')!.bytes, 5 * mb);
    expect(s.find('/r/b')!.bytes, 0);
    expect(s.find('/r/b')!.bigFiles, isEmpty);
    expect(s.find('/r/b')!.measured, 5 * mb, reason: 'a look at /r/b alone finds it');
  });

  test('does not enter another volume', () async {
    final d = FakeDisk()
      ..file('/r/x', 2 * mb)
      ..dir('/r/disk', device: 2)
      ..file('/r/disk/big', 500 * mb);
    final s = await scan(d);
    expect(s.roots.single.bytes, 2 * mb);
    expect(s.find('/r/disk'), isNull);
  });

  test('does not follow links', () async {
    final d = FakeDisk()
      ..file('/other/big', 500 * mb)
      ..link('/r/l', '/other');
    expect((await scan(d)).roots.single.bytes, 0);
  });

  test('an unreadable folder is reported, not empty', () async {
    final d = FakeDisk()..dir('/r/x', readable: false);
    final s = await scan(d);
    expect(s.unreadable, ['/r/x']);
    expect(s.find('/r/x')!.readable, isFalse);
  });

  test('a root that does not exist is left out', () async {
    final s = await scan(FakeDisk()..file('/r/x', 1), ['/r', '/missing']);
    expect(s.roots.map((r) => r.path), ['/r']);
    expect(s.unreadable, isEmpty);
  });

  test('folds what is under 1 MB, keeps its flags', () async {
    final d = FakeDisk()
      ..file('/r/code/big', 3 * mb)
      ..file('/r/code/small/.git/HEAD', 100)
      ..file('/r/code/small/main.py', 900);
    final s = await scan(d);
    final code = s.find('/r/code')!;
    expect(code.children, isEmpty);
    expect(code.repoBelow, isTrue);
    expect(s.roots.single.repoBelow, isTrue);
    expect(code.bytes, 3 * mb + 1000);
    expect(code.fileCount, 3);
    expect(code.markers, isEmpty);
  });

  test('markers belong to their own folder', () async {
    final d = FakeDisk()
      ..file('/r/app/package.json', 100)
      ..file('/r/app/main.tf', 100)
      ..file('/r/app/tool.py', 100)
      ..file('/r/app/data', 2 * mb);
    expect((await scan(d)).find('/r/app')!.markers, {'package.json', '*.tf', '*.py'});
  });

  test('newest comes from deep inside', () async {
    final d = FakeDisk()
      ..file('/r/a/big', 2 * mb, modified: DateTime(2025))
      ..file('/r/a/b/c/new', 10, modified: DateTime(2026, 5));
    expect((await scan(d)).find('/r/a')!.newest, DateTime(2026, 5));
  });

  test('cancel stops the scan', () {
    final cancel = CancelToken()..cancel();
    final d = FakeDisk()..file('/r/x', 1);
    expect(
      Scanner(() => d, isolates: 0).scan(['/r'], cancel: cancel),
      throwsA(isA<ScanCancelled>()),
    );
  });

  test('nested roots are not counted twice', () async {
    final d = FakeDisk()..file('/r/a/x', 5 * mb);
    final s = await scan(d, ['/r/a', '/r']);
    expect(s.roots.map((r) => r.path), ['/r']);
    expect(s.find('/r/a')!.bytes, 5 * mb);
  });

  test('4 isolates give the same tree as inline', () async {
    final dir = tempDir();
    for (var i = 0; i < 2000; i++) {
      final f = File('${dir.path}/d${i % 40}/e${i % 13}/g${i % 7}/f$i')
        ..parent.createSync(recursive: true);
      f.writeAsBytesSync(List.filled(i % 50 == 0 ? 1200000 : 3000, 1));
    }
    Link('${dir.path}/hard').createSync('/');
    Process.runSync('/bin/ln', ['${dir.path}/d0/e0/g0/f0', '${dir.path}/d1/again']);
    final folders = <int>[];
    final inline = await Scanner(BulkDiskReader.new, isolates: 0).scan([dir.path]);
    final four = await Scanner(
      BulkDiskReader.new,
      isolates: 4,
    ).scan([dir.path], onProgress: (p) => folders.add(p.folders));
    expect(dump(four.roots.single), dump(inline.roots.single));
    expect(folders, isNotEmpty);
  });

  test('cancel stops isolates', () async {
    final dir = tempDir();
    for (var i = 0; i < 300; i++) {
      Directory('${dir.path}/a$i/b/c').createSync(recursive: true);
    }
    final cancel = CancelToken();
    final running = Scanner(BulkDiskReader.new, isolates: 2).scan([dir.path], cancel: cancel);
    cancel.cancel();
    await expectLater(running, throwsA(isA<ScanCancelled>()));
  });

  test('scan roots cover what the design lists', () {
    expect(scanRoots('/Users/me'), [
      '/Users/me',
      '/Applications',
      '/Library',
      '/opt',
      '/usr/local',
      '/private/tmp',
      '/private/var',
      '/Users/Shared',
      '/cores',
    ]);
  });
}
