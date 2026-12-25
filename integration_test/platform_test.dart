import 'dart:io';

import 'package:disk_cleaner/bridge/macos_platform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Runs inside the real app. Touches only files it has made itself.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const p = MacosPlatform();
  final home = Platform.environment['HOME']!;
  late Directory dir;

  // In the home folder: a temp folder has no Trash of its own.
  setUp(() => dir = Directory(home).createTempSync('.disk-cleaner-test-'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('moves to the Trash and back', () async {
    final f = File('${dir.path}/disk-cleaner-test 🎬.txt')..writeAsStringSync('x');
    final r = await p.trash(f.path);
    expect(r.error, isNull);
    expect(f.existsSync(), isFalse);
    expect(r.location, startsWith('$home/.Trash/'));
    expect(await p.restore(r.location!, f.path), isNull);
    expect(f.readAsStringSync(), 'x');
  });

  test('restore overwrites nothing, and makes a missing folder again', () async {
    final f = File('${dir.path}/sub/disk-cleaner-test.txt')
      ..parent.createSync()
      ..writeAsStringSync('old');
    final r = await p.trash(f.path);
    f.writeAsStringSync('new');
    expect(await p.restore(r.location!, f.path), isNotNull);
    expect(f.readAsStringSync(), 'new');
    f.parent.deleteSync(recursive: true);
    expect(await p.restore(r.location!, f.path), isNull);
    expect(f.readAsStringSync(), 'old');
  });

  test('a link goes to the Trash as a link', () async {
    final target = File('${dir.path}/target')..writeAsStringSync('x');
    final link = Link('${dir.path}/disk-cleaner-test-link')..createSync(target.path);
    final r = await p.trash(link.path);
    expect(target.existsSync(), isTrue);
    expect(FileSystemEntity.typeSync(r.location!, followLinks: false), FileSystemEntityType.link);
    Link(r.location!).deleteSync();
  });

  test('what is not there is an error, not a crash', () async {
    expect((await p.trash('${dir.path}/missing')).error, isNotNull);
    expect(await p.restore('${dir.path}/missing', '${dir.path}/x'), isNotNull);
  });

  test('facts', () async {
    final v = await p.volumeFacts(home);
    expect(v.total, greaterThan(v.free));
    expect(v.free, greaterThan(0));
    expect(v.purgeable, greaterThanOrEqualTo(0));
    expect((await p.runningApps()).map((a) => a.bundleId), contains('dev.diskcleaner.app'));
    expect(await p.fullDiskAccess(), isA<bool>());
  });
}
