import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/evidence/usage.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/kb.dart';
import '../../support/recognise.dart';

void main() {
  test('one cache item per owner, noting a running owner', () async {
    final items = await recogniseOn(
      FakeDisk()
        ..file('/h/Library/Caches/com.example.editor/x', 5 * mb)
        ..file('/h/Library/Caches/com.example.quiet/x', 6 * mb)
        ..file('/h/Library/Logs/Quiet/x', 7 * mb),
      apps: const [RunningApp('com.example.editor', 'Editor')],
    );
    final caches = {for (final i in items) i.paths.single: i};
    final editor = caches['/h/Library/Caches/com.example.editor']!;
    expect(editor.ownerRunningName, 'Editor');
    expect(editor.title, 'Cache of Editor');
    expect(caches['/h/Library/Caches/com.example.quiet']!.ownerRunningName, isNull);
    expect(caches['/h/Library/Logs/Quiet']!.title, 'Logs of Quiet');
    expect(items.map((i) => i.cls), everyElement(ItemClass.cache));
    expect(items.map((i) => i.tier.base), everyElement(Tier.t0));
    expect(items.map((i) => i.actions.single.method), everyElement(Method.deleteContents));
  });

  test('caches of macOS itself are your call', () async {
    final items = await recogniseOn(FakeDisk()..file('/h/Library/Caches/com.apple.bird/x', 5 * mb));
    expect(items.single.tier.base, Tier.t2);
  });

  test('the Trash', () async {
    final items = await recogniseOn(
      FakeDisk()
        ..file('/h/.Trash/old.zip', 2 * gb)
        ..file('/h/.Trash/folder/x', 1 * gb)
        ..file('/Volumes/Disk/.Trashes/501/y', 1 * gb)
        ..file('/Volumes/Disk/.Trashes/502/y', 1 * gb),
    );
    final home = items.singleWhere((i) => i.paths.single == '/h/.Trash');
    expect(home.bytes, 3 * gb);
    expect(home.what, contains('2 things'));
    expect(home.tier.base, Tier.t1);
    expect(home.category, 'Trash');
    expect(home.actions.single.method, Method.emptyTrash);
    expect(home.restore.dataLost, isTrue);
    final other = items.singleWhere((i) => i.paths.single.startsWith('/Volumes'));
    expect([other.paths.single, other.bytes], ['/Volumes/Disk/.Trashes/501', 1 * gb]);
    expect(items, hasLength(2));
  });

  test('the Trash without access has no action and says why', () async {
    final items = await recogniseOn(FakeDisk()..dir('/h/.Trash', readable: false));
    expect(items.single.actions, isEmpty);
    expect(items.single.what, contains('Full Disk Access'));
  });

  test('an empty Trash is nothing', () async {
    expect(await recogniseOn(FakeDisk()..dir('/h/.Trash')), isEmpty);
  });

  test(
    'programs that tools install among the caches are your call, and stay with the rest',
    () async {
      final items = await recogniseOn(
        FakeDisk()
          ..file('/h/Library/Caches/pypoetry/virtualenvs/shop-py3/x', 900 * mb)
          ..file('/h/Library/Caches/pypoetry/cache/x', 50 * mb)
          ..file('/h/Library/Caches/pypoetry/other/x', 5 * mb)
          ..file('/h/Library/Caches/ms-playwright/chromium-1/x', 500 * mb)
          ..file('/h/Library/Caches/Cypress/13/x', 500 * mb),
      );
      for (final id in ['poetry.environments', 'test.browsers']) {
        final found = items.where((i) => i.ruleId == id);
        expect(found, isNotEmpty, reason: id);
        expect(found.map((i) => i.tier.base).toSet(), {Tier.t2}, reason: id);
        expect(found.map((i) => i.consequence), everyElement(isNot(contains('Nothing breaks'))));
      }
      expect(
        items.where((i) => i.ruleId == 'test.browsers').expand((i) => i.paths),
        unorderedEquals(['/h/Library/Caches/ms-playwright', '/h/Library/Caches/Cypress']),
      );
      for (final i in items.where((i) => i.tier.base == Tier.t0)) {
        for (final p in i.actions.expand((a) => a.paths)) {
          expect(
            '/h/Library/Caches/pypoetry/virtualenvs'.startsWith(p),
            isFalse,
            reason: '${i.id} $p',
          );
        }
      }
    },
  );
}
