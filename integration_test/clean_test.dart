import 'dart:io';

import 'package:disk_cleaner/app/app.dart';
import 'package:disk_cleaner/app/app_model.dart';
import 'package:disk_cleaner/app/compose.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// The whole way through the real app, over a home folder made for this test: scan, plan,
/// remove, History, Restore. It scans and removes nothing outside that folder. It scans in its
/// own process, for the test tool hides where the other one starts: see test_app/ for that.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory home;
  AppModel? model;

  void shell(String script) {
    final r = Process.runSync('/bin/sh', ['-ec', script], workingDirectory: home.path);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }

  setUp(() {
    home = Directory(Platform.environment['HOME']!).createTempSync('.disk-cleaner-test-');
    // An idle project, clean and pushed, and an emulator that was not started for 100 days.
    shell(r'''
      export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
      git init -q --bare server.git
      mkdir -p code/shop/node_modules/big .android/avd/tablet.avd
      cd code/shop
      git init -q -b main
      echo '{"name":"shop"}' > package.json
      echo node_modules > .gitignore
      git add . && git -c user.name=t -c user.email=t@example.com commit -qm first
      git remote add origin ../../server.git && git push -q -u origin main
      dd if=/dev/zero of=node_modules/big/x bs=1m count=200 2>/dev/null
      cd ../..
      dd if=/dev/zero of=.android/avd/tablet.avd/userdata-qemu.img bs=1m count=60 2>/dev/null
      echo 'AvdId=tablet' > .android/avd/tablet.avd/config.ini
      echo "path=$PWD/.android/avd/tablet.avd" > .android/avd/tablet.ini
      find . -exec touch -h -t "$(date -v-100d +%Y%m%d%H%M)" {} +
    ''');
  });

  tearDown(() {
    model?.store.close();
    model?.dispose();
    home.deleteSync(recursive: true);
  });

  testWidgets('scan, plan, remove, restore', (tester) async {
    final m = model = await makeModel(home: home.path, roots: [home.path], ownProcess: false);
    await m.start();
    // One step of 10 GB above what is free now, so there is a goal on any Mac.
    m.saveSettings(m.settings.copyWith(targetBytes: m.volume!.free + 10000000000));
    await tester.pumpWidget(DiskCleanerApp(model: m));
    await tester.pumpAndSettle();

    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 600 && !done(); i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(done(), isTrue);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Scan this Mac'));
    await until(() => m.analysis != null && m.scanning == null);
    expect(m.problem, isNull);

    await tester.tap(find.textContaining('Free '));
    await tester.pumpAndSettle();
    final selected = {for (final r in m.plan!.selected) r.item.item.title: r};
    expect(
      selected.keys,
      unorderedEquals(['shop: dependencies and build output', 'Android emulator: tablet']),
    );

    final project = Directory('${home.path}/code/shop/node_modules');
    final emulator = File('${home.path}/.android/avd/tablet.avd/userdata-qemu.img');
    await tester.tap(find.text('Dry run'));
    await until(() => m.report != null);
    expect(m.report!.rows.map((r) => r.skipped), everyElement(isNull));
    expect([project.existsSync(), emulator.existsSync()], [true, true]);
    await tester.tap(find.text('Back to the plan'));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Remove '));
    await until(() => m.report != null && !m.removing);
    expect(m.scanning, isNull, reason: 'nothing is read again by itself');
    expect(m.report!.rows.map((r) => [r.skipped, r.error]), everyElement([null, null]));
    expect([project.existsSync(), emulator.existsSync()], [false, false]);
    expect(File('${home.path}/code/shop/package.json').existsSync(), isTrue);

    await tester.tap(find.byKey(const ValueKey('nav-history')));
    await tester.pumpAndSettle();
    expect(m.history, hasLength(2));
    await tester.tap(find.text('Restore'));
    await until(() => find.text('Restored').evaluate().isNotEmpty);
    expect(emulator.lengthSync(), 60 * 1024 * 1024);
    expect(File('${home.path}/.android/avd/tablet.ini').existsSync(), isTrue);
  });
}
