import 'dart:io';

import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/store/store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/items.dart';
import '../../support/kb.dart';
import '../../support/temp.dart';

HistoryEntry entry(String title, {Map<String, String> trashed = const {}, int day = 1}) =>
    HistoryEntry(
      time: DateTime(2026, 6, day, 12),
      title: title,
      reason: 'not used for 100 days',
      method: Method.trash,
      paths: ['/h/a 🎬', "/h/it's"],
      expected: 5,
      freed: 4,
      trashed: trashed,
      restore: 'Restore it.',
    );

void main() {
  test('history survives, newest first', () {
    final dir = tempDir().path;
    final s = Store.open(dir);
    s.addHistory(entry('one'));
    final id = s.addHistory(entry('two', trashed: {'/h/a': '/h/.Trash/a'}, day: 2))!;
    expect(
      s.updateHistory(id, s.history().first.copyWith(error: 'no', restored: {'/h/a'}, freed: 9)),
      isTrue,
    );
    s.close();

    final again = Store.open(dir);
    addTearDown(again.close);
    final [two, one] = again.history();
    expect([two.id, two.title, two.freed, two.error], [id, 'two', 9, 'no']);
    expect(two.trashed, {'/h/a': '/h/.Trash/a'});
    expect(two.restored, {'/h/a'});
    expect(two.method, Method.trash);
    expect(two.time, DateTime(2026, 6, 2, 12));
    expect(one.paths, ['/h/a 🎬', "/h/it's"]);
    expect(
      [one.error, one.restored, one.restore, one.reason],
      [null, isEmpty, 'Restore it.', 'not used for 100 days'],
    );
    expect(again.lastProblem, isNull);
  });

  test('settings', () {
    final dir = tempDir().path;
    final s = Store.open(dir);
    final d = s.loadSettings();
    expect(
      [d.targetBytes, d.staleDays, d.candidateBytes, d.neverTouch],
      [null, 90, 500000000, isEmpty],
    );
    expect(
      s.saveSettings(
        const Settings(
          targetBytes: 80 * gb,
          staleDays: 30,
          candidateBytes: 5,
          neverTouch: ['/h/x'],
        ),
      ),
      isTrue,
    );
    s.close();
    final again = Store.open(dir);
    addTearDown(again.close);
    final l = again.loadSettings();
    expect(
      [l.targetBytes, l.staleDays, l.candidateBytes, l.neverTouch],
      [
        80 * gb,
        30,
        5,
        ['/h/x'],
      ],
    );
  });

  test('keeps thirty scans, with the folders of at least 10 MB', () async {
    final s = Store.memory();
    addTearDown(s.close);
    final scan = await scanFake(
      FakeDisk()
        ..file('/h/big/x', 20 * mb)
        ..file('/h/small/x', 9 * mb),
    );
    for (var i = 0; i < 31; i++) {
      expect(s.saveScan(scan, [judged(item('a'), Tier.t0)], 100 + i, 50), isTrue);
    }
    final scans = s.scans();
    expect(scans, hasLength(30));
    expect([scans.first.used, scans.last.used], [130, 101]);
    expect(s.folders(scans.first.id), {'/h': 29 * mb, '/h/big': 20 * mb});
    expect(s.countItems(), 30);
  });

  test('a full disk: writing says no, reading goes on', () async {
    final s = Store.memory();
    addTearDown(s.close);
    s.addHistory(entry('before'));
    s.limitSizeForTest();
    var refused = false;
    for (var i = 0; i < 2000 && !refused; i++) {
      refused = s.addHistory(entry('x' * 2000)) == null;
    }
    expect(refused, isTrue);
    expect(s.lastProblem, contains('full'));
    expect(s.saveSettings(Settings(neverTouch: ['/h/${'y' * 200000}'])), isFalse);
    final d = FakeDisk();
    for (var i = 0; i < 500; i++) {
      d.file('/h/folder-with-a-long-name-$i/x', 11 * mb);
    }
    expect(s.saveScan(await scanFake(d), [], 1, 1), isFalse);
    expect(s.scans(), isEmpty, reason: 'no half of a scan');
    expect(s.history().last.title, 'before');
    expect(s.loadSettings().staleDays, 90);
  });

  test('a damaged file is set aside', () {
    final dir = tempDir().path;
    File('$dir/disk-cleaner.db').writeAsStringSync('this is not a database ' * 100);
    final s = Store.open(dir);
    addTearDown(s.close);
    expect(s.history(), isEmpty);
    expect(s.addHistory(entry('new')), isNotNull);
    expect(Directory(dir).listSync().map((f) => f.path), contains('$dir/disk-cleaner.db.damaged'));
  });

  test('a place that cannot be written to still gives a working store', () {
    final s = Store.open('/dev/null/nowhere');
    addTearDown(s.close);
    expect(s.lastProblem, isNotNull);
    expect(s.loadSettings().staleDays, 90);
    expect(s.addHistory(entry('kept in memory')), isNotNull);
    expect(s.notSaved, isNotNull);
    expect(s.lastProblem, isNotNull, reason: 'a write to memory is not saved');
    expect(s.retry(), isFalse);
  });

  test('when the place can be written to again, everything moves there', () {
    final dir = tempDir().path;
    final other = Store.open('$dir/app');
    other
      ..addHistory(entry('from before'))
      ..saveSettings(const Settings(staleDays: 30, neverTouch: ['/h/a']))
      ..close();
    Directory('$dir/app').renameSync('$dir/away');
    File('$dir/app').createSync(); // in the way
    final s = Store.open('$dir/app');
    addTearDown(() => s.close());
    final id = s.addHistory(entry('in memory'))!;
    s.saveSettings(const Settings(neverTouch: ['/h/b']));
    expect(s.retry(), isFalse);
    File('$dir/app').deleteSync();
    Directory('$dir/away').renameSync('$dir/app');
    expect(s.retry(), isTrue);
    expect([s.notSaved, s.lastProblem], [null, null]);
    expect(s.updateHistory(id, entry('changed after')), isTrue);
    final again = Store.open('$dir/app');
    addTearDown(again.close);
    expect(again.history().map((e) => e.title), unorderedEquals(['from before', 'changed after']));
    expect(again.loadSettings().neverTouch, unorderedEquals(['/h/a', '/h/b']));
  });
}
