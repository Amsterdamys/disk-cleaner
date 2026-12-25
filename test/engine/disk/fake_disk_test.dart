import 'package:disk_cleaner/engine/disk/entry.dart';
import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('behaves like a disk', () {
    final d = FakeDisk()
      ..file('/a/b/f', 5000)
      ..link('/a/l', '/a/b')
      ..dir('/a/closed', readable: false);
    expect(
      d.list('/a').entries.map((e) => e.name),
      unorderedEquals(['b', 'l', 'closed']),
    );
    expect(d.stat('/a/b/f')!.allocated, 5000);
    expect(d.stat('/a/l')!.type, EntryType.link);
    expect(d.list('/a/closed').readable, isFalse);
    expect(d.list('/a/l').readable, isFalse);
    expect(d.stat('/a/x'), isNull);
    d.remove('/a/b');
    expect(d.stat('/a/b/f'), isNull);
    expect(d.stat('/a/b/f'), isNull);
  });
}
