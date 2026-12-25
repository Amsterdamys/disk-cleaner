import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/guard/fingerprint.dart';
import 'package:flutter_test/flutter_test.dart';

const mb = 1000000;

void main() {
  test('a grown folder is a change, a shrunk one is not', () {
    final d = FakeDisk()..dir('/a');
    final plan = Fingerprint.of(d, '/a', 100 * mb)!;
    expect(plan.changedSince(Fingerprint.of(d, '/a', 111 * mb)!), 'changed since the plan');
    expect(plan.changedSince(Fingerprint.of(d, '/a', 109 * mb)!), isNull);
    expect(plan.changedSince(Fingerprint.of(d, '/a', 50 * mb)!), isNull);
  });

  test('a new inner entry alone is not a change', () {
    final d = FakeDisk()..dir('/a', modified: DateTime(2026));
    final plan = Fingerprint.of(d, '/a', 100)!;
    final again = FakeDisk()..dir('/a', modified: DateTime(2027));
    final now = Fingerprint.of(again, '/a', 100)!;
    expect(plan.inode, now.inode);
    expect(plan.changedSince(now), isNull);
  });

  test('another inode is a change', () {
    final d = FakeDisk()..dir('/a');
    final plan = Fingerprint.of(d, '/a', 100)!;
    d
      ..remove('/a')
      ..dir('/a');
    expect(plan.changedSince(Fingerprint.of(d, '/a', 100)!), isNotNull);
  });

  test('a folder that became a link is a change', () {
    final d = FakeDisk()..dir('/a');
    final plan = Fingerprint.of(d, '/a', 100)!;
    d
      ..remove('/a')
      ..link('/a', '/b');
    expect(plan.changedSince(Fingerprint.of(d, '/a', 100)!), isNotNull);
  });

  test('a file: size and time count', () {
    final d = FakeDisk()..file('/f', 100, inode: 5, modified: DateTime(2026));
    final plan = Fingerprint.of(d, '/f', 100)!;
    expect(plan.changedSince(Fingerprint.of(d, '/f', 100)!), isNull);
    d.file('/f', 100, inode: 5, modified: DateTime(2027));
    expect(plan.changedSince(Fingerprint.of(d, '/f', 100)!), isNotNull);
    d.file('/f', 90, inode: 5, modified: DateTime(2026));
    expect(plan.changedSince(Fingerprint.of(d, '/f', 90)!), isNotNull);
  });

  test('nothing there, no fingerprint', () => expect(Fingerprint.of(FakeDisk(), '/x', 0), isNull));
}
