import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/evidence/usage.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/kb.dart';
import '../../support/recognise.dart';

void main() {
  test('the emulator is one item with two actions', () async {
    const avd = '/h/.android/avd/phone.avd';
    final items = await recogniseOn(
      FakeDisk()
        ..file('$avd/userdata-qemu.img', 4 * gb, modified: daysAgo(100))
        ..file('$avd/snapshots/default/ram.bin', 1 * gb, modified: daysAgo(120))
        ..file('$avd/sdcard.img', 500 * mb, modified: daysAgo(120))
        ..file('/h/.android/avd/phone.ini', 100),
    );
    final i = items.byRule('android.avd');
    expect(i.id, 'android.avd:~/.android/avd/phone.avd');
    expect(i.title, 'Android emulator: phone');
    expect(i.what, contains('“phone”'));
    expect(i.bytes, 5500 * mb + 100);
    expect(i.lastUsed, daysAgo(100));
    expect(i.held.argsContain, 'phone');
    expect(i.lockFile, isNull);
    final [wipe, delete] = i.actions;
    expect(wipe.paths, unorderedEquals(['$avd/userdata-qemu.img', '$avd/snapshots']));
    expect(wipe.bytes, 5 * gb);
    expect(delete.paths, [avd, '/h/.android/avd/phone.ini']);
    expect(delete.bytes, i.bytes);
    expect(i.actions.map((a) => a.method), everyElement(Method.trash));
  });

  test('a lock file is noticed', () async {
    const avd = '/h/.android/avd/phone.avd';
    final items = await recogniseOn(
      FakeDisk()
        ..file('$avd/userdata-qemu.img', 4 * gb)
        ..file('$avd/hardware-qemu.ini.lock', 0),
    );
    expect(items.byRule('android.avd').lockFile, 'hardware-qemu.ini.lock');
  });

  test('the deeper rule takes its bytes from the outer', () async {
    final d = FakeDisk()
      ..file('/h/Library/Caches/pip/x', 2 * gb)
      ..file('/h/Library/Caches/com.example/x', 1 * gb);
    final items = await recogniseOn(d);
    expect(items.byRule('pip.cache').bytes, 2 * gb);
    expect(items.byRule('app.cache').paths, ['/h/Library/Caches/com.example']);
    expect(items, hasLength(2));
  });

  test('removing the outer thing never removes the inner one', () async {
    const c = '/private/tmp/claude-501';
    final d = FakeDisk()
      ..file('$c/s/123/x', 5 * mb, modified: daysAgo(3))
      ..file('$c/s/456/x', 6 * mb, modified: daysAgo(3))
      ..file('$c/other/y', 7 * mb, modified: daysAgo(3))
      ..file('$c/loose', 8 * mb, modified: daysAgo(3));
    final items = await recogniseOn(d);
    final outer = items.byRule('tmp.private');
    expect(items.where((i) => i.ruleId == 'ai.claude.scratch'), hasLength(2));
    expect(outer.bytes, 15 * mb);
    expect(outer.actions.single.paths, unorderedEquals(['$c/other', '$c/loose']));
    expect(outer.actions.single.bytes, 15 * mb);
  });

  test('sum of items never exceeds the tree', () async {
    final d = FakeDisk()
      ..file('/h/Library/Caches/pip/x', 2 * gb)
      ..file('/h/Library/Caches/com.example/x', 1 * gb)
      ..file('/h/code/shop/.git/HEAD', 100)
      ..file('/h/code/shop/package.json', 100)
      ..file('/h/code/shop/node_modules/a/x', 1 * gb)
      ..file('/h/code/shop/film', 1 * gb)
      ..file('/private/tmp/claude-501/s/123/x', 5 * mb);
    final scan = await scanFake(d);
    final total = scan.roots.fold(0, (s, r) => s + r.bytes);
    final sum = (await recogniseOn(d)).fold(0, (s, i) => s + i.bytes);
    expect(sum, lessThanOrEqualTo(total));
    expect(sum, greaterThan(total - 5 * mb));
  });

  test('kept entries are not in the action or its bytes', () async {
    const p = '/h/.claude/projects/-h-www-app';
    final items = await recogniseOn(
      FakeDisk()
        ..file('$p/1.jsonl', 3 * mb)
        ..file('$p/1/part/x', 4 * mb)
        ..file('$p/memory/notes.md', 2 * mb),
    );
    final i = items.byRule('ai.claude.sessions');
    expect(i.actions.single.paths, unorderedEquals(['$p/1.jsonl', '$p/1']));
    expect(i.actions.single.bytes, 7 * mb);
    expect(i.title, 'Claude Code conversations: www-app');
  });

  test('conversations that began in the home folder have a readable name', () async {
    final items = await recogniseOn(FakeDisk()..file('/h/.claude/projects/-h/1.jsonl', 3 * mb));
    expect(items.single.title, 'Claude Code conversations: home folder');
  });

  test('editor history inside a cache folder is kept', () async {
    const j = '/h/Library/Caches/JetBrains';
    final items = await recogniseOn(
      FakeDisk()
        ..file('$j/Editor1/index/x', 3 * mb)
        ..file('$j/Editor1/LocalHistory/x', 4 * mb)
        ..file('$j/Editor2/x', 5 * mb),
    );
    final a = items.byRule('app.cache').actions.single;
    expect(a.paths, unorderedEquals(['$j/Editor1/index', '$j/Editor2']));
    expect(a.method, Method.delete, reason: 'the entries themselves go, not just their contents');
    expect(a.bytes, 8 * mb);
  });

  test('two places of one cache are one item', () async {
    final items = await recogniseOn(
      FakeDisk()
        ..file('/h/.cargo/registry/x', 3 * mb)
        ..file('/h/.cargo/git/x', 4 * mb),
    );
    final i = items.single;
    expect(i.paths, ['/h/.cargo/registry', '/h/.cargo/git']);
    expect(i.bytes, 7 * mb);
    expect(i.actions.single.method, Method.deleteContents);
  });

  test('says whether a temp entry is ours, also for a file', () async {
    final items = await recogniseOn(
      FakeDisk()
        ..file('/private/tmp/ours.bin', 5 * mb)
        ..file('/private/tmp/theirs.bin', 5 * mb, owner: 0),
    );
    final byPath = {for (final i in items) i.paths.single: i};
    expect(byPath['/private/tmp/ours.bin']!.ownedByUser, isTrue);
    expect(byPath['/private/tmp/theirs.bin']!.ownedByUser, isFalse);
    expect(byPath['/private/tmp/ours.bin']!.actions.single.paths, ['/private/tmp/ours.bin']);
  });

  test('notes a running owner', () async {
    final items = await recogniseOn(
      FakeDisk()
        ..file('/private/var/folders/xx/yy/C/com.example.editor/x', 5 * mb)
        ..file('/h/Library/Application Support/Cursor/CachedData/x', 6 * mb),
      apps: const [RunningApp('com.example.editor', 'Editor'), RunningApp('com.x', 'Cursor')],
    );
    expect(items.byRule('tmp.usercache').ownerRunningName, 'Editor');
    expect(items.byRule('ai.cursor.cache').ownerRunningName, 'Cursor');
  });

  test('an empty rule match gives no item', () async {
    expect(await recogniseOn(FakeDisk()..dir('/h/.npm/_cacache')), isEmpty);
  });

  test('biggest first, with where each fact comes from', () async {
    final items = await recogniseOn(
      FakeDisk()
        ..file('/h/.npm/_cacache/x', 1 * gb)
        ..file('/h/.pub-cache/hosted/x', 2 * gb),
    );
    expect(items.map((i) => i.ruleId), ['pub.cache', 'npm.cache']);
    expect(items.first.evidence, isNotEmpty);
    expect(items.first.evidence.every((e) => e.fact.isNotEmpty && e.source.isNotEmpty), isTrue);
  });
}
