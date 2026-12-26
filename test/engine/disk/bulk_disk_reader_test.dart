import 'dart:io';

import 'package:disk_cleaner/engine/disk/bulk_disk_reader.dart';
import 'package:disk_cleaner/engine/disk/disk_reader.dart';
import 'package:disk_cleaner/engine/disk/entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../support/temp.dart';

int sumTree(DiskReader reader, String root) {
  final seen = <int>{};
  var total = reader.stat(root)!.allocated;
  final stack = [root];
  while (stack.isNotEmpty) {
    final dir = stack.removeLast();
    for (final e in reader.list(dir).entries) {
      if (e.type == EntryType.dir) stack.add(p.join(dir, e.name));
      if (e.linkCount > 1 && e.type != EntryType.dir && !seen.add(e.inode)) continue;
      total += e.allocated;
    }
  }
  return total;
}

void main() {
  final reader = BulkDiskReader();
  const oddNames = ['emoji 🎬', "it's", 'line\nbreak', 'e\u0301cole', 'plain.txt'];

  test('sizes equal du, with sparse files, hard links and odd names', () {
    final dir = tempDir();
    writeBytes('${dir.path}/three', 3000000);
    final sparse = File('${dir.path}/sparse')..writeAsBytesSync([1]);
    sparse.openSync(mode: FileMode.append)
      ..truncateSync(50000000)
      ..closeSync();
    Process.runSync('/bin/ln', ['${dir.path}/three', '${dir.path}/three-again']);
    Link('${dir.path}/root').createSync('/');
    for (final n in oddNames) {
      writeBytes('${dir.path}/sub/$n', 10000);
    }
    final out = Process.runSync('/usr/bin/du', ['-skx', dir.path]).stdout as String;
    expect(sumTree(reader, dir.path) ~/ 1024, closeTo(int.parse(out.split('\t').first), 64));
    final s = reader.stat(sparse.path)!;
    expect(s.logical, 50000000);
    expect(s.allocated, lessThan(1000000));
  });

  test('a name read from the disk opens the same file', () {
    final dir = tempDir();
    for (final n in oddNames) {
      writeBytes('${dir.path}/$n', 10);
    }
    final names = reader.list(dir.path).entries.map((e) => e.name).toList();
    expect(names, hasLength(oddNames.length));
    for (final n in names) {
      expect(reader.stat(p.join(dir.path, n))?.logical, 10, reason: n);
    }
  });

  test('a link is a link, also when its target is missing', () {
    final dir = tempDir();
    Link('${dir.path}/l').createSync('/nowhere');
    expect(reader.stat('${dir.path}/l')!.type, EntryType.link);
    expect(reader.list(dir.path).entries.single.type, EntryType.link);
  });

  test('listing does not go through a link', () {
    final dir = tempDir();
    writeBytes('${dir.path}/real/f', 10);
    Link('${dir.path}/l').createSync('${dir.path}/real');
    expect(reader.list('${dir.path}/l').readable, isFalse);
  });

  test('an unreadable folder says so', () {
    final dir = tempDir();
    writeBytes('${dir.path}/closed/f', 10);
    Process.runSync('/bin/chmod', ['000', '${dir.path}/closed']);
    expect(reader.list('${dir.path}/closed').readable, isFalse);
  });

  test('what is missing is null, not an error', () {
    expect(reader.stat('/nowhere/at/all'), isNull);
    expect(reader.list('/nowhere/at/all').readable, isFalse);
  });

  test('5,000 entries in one folder are all listed once', () {
    final dir = tempDir();
    for (var i = 0; i < 5000; i++) {
      File('${dir.path}/file-with-a-longer-name-$i').createSync();
    }
    final names = reader.list(dir.path).entries.map((e) => e.name).toList();
    expect(names, hasLength(5000));
    expect(names.toSet(), hasLength(5000));
  });

  test('reports time, owner, inode and links as stat does', () {
    final dir = tempDir();
    final f = writeBytes('${dir.path}/f', 5000)..setLastModifiedSync(DateTime(2026, 3, 4, 5, 6, 7));
    Process.runSync('/bin/ln', [f.path, '${dir.path}/g']);
    final e = reader.list(dir.path).entries.firstWhere((e) => e.name == 'f');
    final out = Process.runSync('/usr/bin/stat', ['-f', '%i %l %u %d', f.path]).stdout as String;
    expect('${e.inode} ${e.linkCount} ${e.owner} ${e.device}', out.trim());
    expect(e.modified, DateTime(2026, 3, 4, 5, 6, 7));
    final again = reader.stat(f.path)!;
    expect([again.inode, again.allocated, again.modified], [e.inode, e.allocated, e.modified]);
  });

  test('the real path: links followed, spelled as the disk spells it', () {
    final d = tempDir().path;
    // か and a mark, as some tools write it, next to the one-character form.
    writeBytes('$d/Keep/\u304B\u3099/x', 1);
    Link('$d/l').createSync('$d/Keep');
    final disk = BulkDiskReader();
    expect(disk.realPath('$d/l/\u304C'), '$d/Keep/\u304B\u3099');
    expect(disk.realPath('$d/keep'), '$d/Keep');
    expect(disk.realPath('$d/none'), isNull);
    expect(disk.realPath('/tmp'), '/private/tmp');
  });

  test('says when a file was last opened', () {
    final dir = tempDir();
    final file = File('${dir.path}/film')..writeAsBytesSync([1]);
    file.setLastModifiedSync(DateTime(2024, 3, 1));
    file.setLastAccessedSync(DateTime(2025, 6, 7, 8));
    for (final e in [reader.stat(file.path)!, reader.list(dir.path).entries.single]) {
      expect(e.modified, DateTime(2024, 3, 1));
      expect(e.opened, DateTime(2025, 6, 7, 8));
      expect(e.owner, greaterThan(0), reason: 'what follows it is still read right');
      expect(e.logical, 1);
    }
  });
}
