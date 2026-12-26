import 'dart:async';

import 'package:disk_cleaner/app/app.dart';
import 'package:disk_cleaner/app/app_model.dart';
import 'package:disk_cleaner/engine/analysis.dart';
import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/execute/executor.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/plan/plan.dart';
import 'package:disk_cleaner/engine/platform/platform_services.dart';
import 'package:disk_cleaner/engine/scan/scanner.dart';
import 'package:disk_cleaner/engine/store/store.dart';
import 'package:disk_cleaner/engine/verdict/judge.dart';
import 'package:disk_cleaner/engine/wire.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_platform.dart';
import 'items.dart';
import 'kb.dart';
import 'recognise.dart';

/// Example things in every tier; none of them from a real Mac.
List<JudgedItem> exampleItems() => [
  judged(item('Docker cache', size: 20, category: 'Docker'), Tier.t0, 'it comes back by itself'),
  judged(item('Package downloads', size: 1.5, category: 'Homebrew'), Tier.t0),
  judged(
    item(
      'Idle project',
      size: 3,
      cls: ItemClass.build,
      category: 'Project dependencies and build output',
    ),
    Tier.t0,
    'not used for 200 days',
  ),
  judged(
    item(
      'Emulator: tablet',
      size: 14.6,
      cls: ItemClass.state,
      category: 'Android emulators and SDK',
    ),
    Tier.t1,
    'not used for 120 days',
  ),
  judged(
    item('Emulator: phone', size: 11, cls: ItemClass.state, category: 'Android emulators and SDK'),
    Tier.t2,
    'last used 2 days ago',
  ),
  judged(item('Video files', size: 8, cls: ItemClass.personal, category: 'Downloads'), Tier.t2),
  judged(
    item('Simulators', size: 24, actions: const [], category: 'iOS simulators'),
    Tier.notOffered,
    'explained only',
  ),
];

Analysis exampleAnalysis([List<JudgedItem>? items, DateTime? finished]) => Analysis.of(
  finished: finished ?? now,
  volume: VolumeFacts(total: 500 * gb, free: 38 * gb),
  items: [...items ?? exampleItems()]..sort((a, b) => b.item.bytes.compareTo(a.item.bytes)),
  tree: const [],
  unreadBytes: 60 * gb,
  unreadable: const [],
  files: 5000,
);

/// The app model with everything around it under the test's control.
class Harness {
  Harness({
    Store? store,
    bool access = true,
    List<JudgedItem>? items,
    DateTime Function()? clock,
    SavedScan? saved,
  }) : store = store ?? Store.memory(),
       platform = FakePlatform(access: access),
       result = exampleAnalysis(items) {
    addTearDown(this.store.close);
    model = AppModel(
      platform: platform,
      store: this.store,
      disk: disk,
      home: '/h',
      clock: clock ?? () => now,
      saved: saved,
      analyse:
          (settings, volume, apps, expectedFiles, {required onProgress, required cancel}) async {
            scans++;
            expected = expectedFiles;
            report = onProgress;
            token = cancel;
            await scanGate?.future;
            if (cancel.cancelled) throw ScanCancelled();
            if (failure != null) throw failure!;
            return finished == null ? result : exampleAnalysis(null, finished);
          },
      run: (settings, plan, {required dryRun, required onProgress}) async {
        runs.add(dryRun);
        progress = onProgress;
        await runGate?.future;
        return runResult?.call(plan, dryRun) ??
            RunReport(
              freeBefore: 38 * gb,
              freeAfter: dryRun ? 38 * gb : 38 * gb + plan.atOnceBytes,
              dryRun: dryRun,
              emptied: plan.emptyAtEnd,
              rows: [
                for (final r in plan.selected)
                  RowResult(r, freed: dryRun || r.undoable ? 0 : r.action.bytes),
              ],
            );
      },
    );
    addTearDown(model.dispose);
  }

  final Store store;
  final FakePlatform platform;
  final disk = FakeDisk();
  late final AppModel model;
  Analysis result;
  Object? failure;

  /// When set, a scan gives the example things, read at this time.
  DateTime? finished;
  Completer<void>? scanGate, runGate;
  RunReport Function(Plan plan, bool dryRun)? runResult;
  late void Function(ScanProgress) report;
  late void Function(int, int, String) progress;
  late CancelToken token;
  int scans = 0, expected = 0;
  final runs = <bool>[];
}

/// Shows the whole app at [size]. An overflow anywhere fails the test.
Future<void> pumpApp(
  WidgetTester tester,
  Harness h, {
  Size size = const Size(1400, 900),
  double textScale = 1,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(DiskCleanerApp(model: h.model));
  await tester.pump();
}

/// Window sizes and text sizes every screen must fit.
const fits = [
  (Size(1400, 900), 1.0),
  (Size(1400, 900), 1.3),
  (Size(1100, 720), 1.0),
  (Size(1100, 720), 1.3),
];
