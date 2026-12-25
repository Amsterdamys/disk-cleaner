import 'package:disk_cleaner/bridge/macos_platform.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('disk_cleaner/platform');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  void answer(Object? Function(MethodCall) reply) {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c);
      return reply(c);
    });
  }

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  const p = MacosPlatform();

  test('trash gives the new place', () async {
    answer((_) => '/h/.Trash/x');
    final r = await p.trash('/h/x');
    expect([r.location, r.error], ['/h/.Trash/x', null]);
    expect(calls.single.method, 'trash');
    expect(calls.single.arguments, {'path': '/h/x'});
  });

  test('a refused trash is a result', () async {
    answer((_) => throw PlatformException(code: 'trash', message: 'No permission'));
    final r = await p.trash('/h/x');
    expect([r.location, r.error], [null, 'No permission']);
  });

  test('choosing a folder, or not', () async {
    answer((_) => '/h/x');
    expect(await p.chooseFolder(), '/h/x');
    answer((_) => null);
    expect(await p.chooseFolder(), isNull);
  });

  test('restore', () async {
    answer((_) => null);
    expect(await p.restore('/h/.Trash/x', '/h/x'), isNull);
    expect(calls.single.arguments, {'trashed': '/h/.Trash/x', 'original': '/h/x'});
    answer((_) => throw PlatformException(code: 'restore', message: 'Something is there'));
    expect(await p.restore('/h/.Trash/x', '/h/x'), 'Something is there');
  });

  test('volume facts', () async {
    answer((_) => {'total': 500, 'free': 38, 'purgeable': 7});
    final v = await p.volumeFacts('/');
    expect([v.total, v.free, v.purgeable, v.used], [500, 38, 7, 462]);
    expect(calls.single.arguments, {'path': '/'});
  });

  test('running apps', () async {
    answer(
      (_) => [
        {'id': 'com.example.editor', 'name': 'Editor'},
        {'id': null, 'name': 'Tool'},
      ],
    );
    final apps = await p.runningApps();
    expect(apps.map((a) => '${a.bundleId}|${a.name}'), ['com.example.editor|Editor', '|Tool']);
  });

  test('access, its settings, and showing in Finder', () async {
    answer((c) => c.method == 'fullDiskAccess' ? true : null);
    expect(await p.fullDiskAccess(), isTrue);
    await p.openFullDiskAccessSettings();
    await p.reveal('/h/x');
    expect(calls.map((c) => c.method), ['fullDiskAccess', 'openFullDiskAccessSettings', 'reveal']);
    expect(calls.last.arguments, {'path': '/h/x'});
  });
}
