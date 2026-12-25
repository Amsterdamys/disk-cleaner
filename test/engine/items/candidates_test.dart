import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/kb.dart';
import '../../support/recognise.dart';

void main() {
  Future<List<Item>> candidates(FakeDisk d) async =>
      (await recogniseOn(d)).where((i) => i.candidate).toList();

  test('goes down to the folder that holds the bytes', () async {
    final c = await candidates(
      FakeDisk()
        ..file('/h/lab/out/frames/a', 900 * mb)
        ..file('/h/lab/out/log', 60 * mb)
        ..file('/h/lab/notes', 40 * mb),
    );
    expect(c.single.paths, ['/h/lab/out/frames']);
    expect(c.single.bytes, 900 * mb);
    expect(c.single.what, 'Not identified yet.');
    expect(c.single.consequence, 'Unknown. Look inside before you decide.');
    expect(c.single.category, 'Unrecognised');
    expect(c.single.cls, ItemClass.unknown);
    expect(c.single.actions.single.method, Method.trash);
    expect(c.single.tier.base, Tier.t2);
  });

  test('stops when no child holds 80%', () async {
    final c = await candidates(
      FakeDisk()
        ..file('/h/lab/a/x', 600 * mb)
        ..file('/h/lab/b/x', 600 * mb),
    );
    expect(c.single.paths, ['/h/lab']);
    expect(c.single.bytes, 1200 * mb);
  });

  test('small things are not worth a verdict', () async {
    expect(await candidates(FakeDisk()..file('/h/lab/a', 499 * mb)), isEmpty);
  });

  test('a folder with a repository below is never one', () async {
    final c = await candidates(
      FakeDisk()
        ..file('/h/lab/data/x', 600 * mb)
        ..file('/h/lab/more/x', 600 * mb)
        ..file('/h/lab/tiny/.git/HEAD', 100),
    );
    expect(c.map((i) => i.paths.single), unorderedEquals(['/h/lab/data', '/h/lab/more']));
  });

  test('a folder with a project below is never one', () async {
    final c = await candidates(
      FakeDisk()
        ..file('/h/lab/data/x', 600 * mb)
        ..file('/h/lab/app/package.json', 100)
        ..file('/h/lab/app/x', 2 * mb),
    );
    expect(c.map((i) => i.paths.single), ['/h/lab/data']);
  });

  test('a repository in a hidden folder is named, and no part of it is offered', () async {
    final c = await candidates(
      FakeDisk()
        ..file('/h/.tool/plugin/.git/objects/x', 900 * mb)
        ..file('/h/.tool/plugin/data/x', 600 * mb),
    );
    expect(c.single.paths, ['/h/.tool/plugin']);
    expect(c.single.actions, isEmpty);
    expect(c.single.consequence, contains('git repository'));
  });

  test('a folder that holds a photo library is never one', () async {
    final c = await candidates(
      FakeDisk()
        ..file('/h/old/Family.photoslibrary/x', 5 * mb)
        ..file('/h/old/a/x', 600 * mb)
        ..file('/h/old/b/x', 600 * mb),
    );
    expect(c.map((i) => i.paths.single), unorderedEquals(['/h/old/a', '/h/old/b']));
  });

  test('a large file is one', () async {
    final c = await candidates(
      FakeDisk()
        ..file('/h/Downloads/film.mov', 1200 * mb)
        ..file('/h/Downloads/other.zip', 600 * mb),
    );
    expect(c.map((i) => i.paths.single), ['/h/Downloads/film.mov', '/h/Downloads/other.zip']);
    expect(c.first.title, 'film.mov');
  });

  test('a file inside a candidate folder is not named twice', () async {
    final c = await candidates(FakeDisk()..file('/h/lab/big', 1200 * mb));
    expect(c.single.paths, ['/h/lab']);
  });

  test('inside Documents it is personal', () async {
    final c = await candidates(FakeDisk()..file('/h/Documents/old/x', 600 * mb));
    expect(c.single.cls, ItemClass.personal);
    expect(c.single.tier.base, Tier.t2);
    expect(c.single.actions.single.method, Method.trash);
  });

  test('inside iCloud it is explain-only', () async {
    final c = await candidates(
      FakeDisk()..file('/h/Library/Mobile Documents/com~apple~CloudDocs/old/x', 600 * mb),
    );
    expect(c.single.actions, isEmpty);
    expect(c.single.tier.base, Tier.notOffered);
    expect(c.single.consequence, contains('every device'));
  });

  test('outside the removable roots it is explain-only', () async {
    final c = await candidates(FakeDisk()..file('/Library/Big/x', 600 * mb));
    expect(c.single.actions, isEmpty);
    expect(c.single.tier.base, Tier.notOffered);
  });

  test('claimed bytes do not count, and are not removed with it', () async {
    final items = await recogniseOn(
      FakeDisk()
        ..file('/h/.gradle/caches/x', 5 * gb)
        ..file('/h/.gradle/daemon/x', 300 * mb),
    );
    expect(items.map((i) => i.ruleId), ['gradle.caches']);

    final more = await candidates(
      FakeDisk()
        ..file('/h/.gradle/caches/x', 5 * gb)
        ..file('/h/.gradle/daemon/x', 400 * mb)
        ..file('/h/.gradle/native/x', 400 * mb),
    );
    expect(more.single.bytes, 800 * mb);
    expect(
      more.single.actions.single.paths,
      unorderedEquals(['/h/.gradle/daemon', '/h/.gradle/native']),
    );
  });

  test('all large bytes of the home folder end up in some item', () async {
    final d = FakeDisk()
      ..file('/h/films/a.mov', 3 * gb)
      ..file('/h/Library/Application Support/Editor/x', 2 * gb)
      ..file('/h/.npm/_cacache/x', 1 * gb);
    expect((await recogniseOn(d)).fold(0, (s, i) => s + i.bytes), 6 * gb);
  });
}
