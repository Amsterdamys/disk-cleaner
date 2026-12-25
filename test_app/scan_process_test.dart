import 'dart:io';

import 'package:disk_cleaner/bridge/scan_process.dart';
import 'package:disk_cleaner/engine/kb/paths.dart';
import 'package:disk_cleaner/engine/platform/platform_services.dart';
import 'package:disk_cleaner/engine/platform/process_runner.dart';
import 'package:disk_cleaner/engine/scan/scanner.dart';
import 'package:disk_cleaner/engine/store/store.dart';
import 'package:disk_cleaner/engine/wire.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/support/kb.dart';
import '../test/support/temp.dart';

/// The built app (`make build`) as the process that scans, over a home folder made here.
void main() {
  final app = File(
    'build/macos/Build/Products/Release/Disk Cleaner.app/Contents/MacOS/Disk Cleaner',
  );

  test('scans without a window, says how far it is, and saves the result', () async {
    expect(app.existsSync(), isTrue, reason: 'run make build first');
    final home = tempDir().path;
    writeBytes('$home/.npm/_cacache/x', 3000000);
    for (var i = 0; i < 40; i++) {
      writeBytes('$home/code/shop/src/$i/x', 1000);
    }
    writeBytes('$home/code/shop/package.json', 100);
    writeBytes('$home/code/shop/node_modules/x', 2000000);
    final seen = <ScanProgress>[];
    final a = await ScanProcess(executable: app.absolute.path).run(
      ScanRequest(
        paths: await resolveUserPaths(SystemProcessRunner(), {
          ...Platform.environment,
          'HOME': home,
        }),
        settings: const Settings(),
        volume: const VolumeFacts(total: 500 * gb, free: 400 * gb),
        apps: const [],
        ruleTexts: ruleTexts(),
        appData: '$home/data',
        now: DateTime.now(),
        roots: [home],
        storeFolder: '$home/data',
      ),
      onProgress: seen.add,
      cancel: CancelToken(),
    );
    expect(
      a.items.map((j) => j.item.ruleId),
      containsAll(['npm.cache', 'project.build', 'project.source']),
    );
    expect([seen.last.share, seen.last.step], [1, ScanStep.checking]);
    expect(SavedScan('$home/data').load()!.items, hasLength(a.items.length));
    final left = Process.runSync('/usr/bin/pgrep', ['-f', '${app.absolute.path} --scan-worker']);
    expect(left.stdout, isEmpty, reason: 'it is gone when it is done');
  });
}
