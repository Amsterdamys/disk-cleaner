import 'dart:io';

import 'package:flutter/services.dart';

import '../bridge/macos_platform.dart';
import '../engine/analysis.dart';
import '../engine/disk/bulk_disk_reader.dart';
import '../engine/execute/executor.dart';
import '../engine/guard/guard.dart';
import '../engine/kb/paths.dart';
import '../engine/platform/process_runner.dart';
import '../engine/store/store.dart';
import 'app_model.dart';

/// Puts the real parts together. A test gives another [home] and scans only [roots].
Future<AppModel> makeModel({String? home, List<String>? roots}) async {
  const platform = MacosPlatform();
  final run = SystemProcessRunner();
  final assets = await AssetManifest.loadFromAssetBundle(rootBundle);
  final (paths, texts) = await (
    resolveUserPaths(run, {...Platform.environment, 'HOME': ?home}),
    Future.wait([
      for (final a in assets.listAssets())
        if (a.startsWith('assets/kb/'))
          rootBundle.loadString(a).then((text) => MapEntry(a.split('/').last, text)),
    ]),
  ).wait;
  final ruleTexts = Map.fromEntries(texts);
  final appData = '${paths.home}/Library/Application Support/dev.diskcleaner.app';
  final store = Store.open(appData);
  final disk = BulkDiskReader();

  return AppModel(
    platform: platform,
    store: store,
    disk: disk,
    home: paths.home,
    analyse: (settings, volume, apps, {required onProgress, required cancel}) => analyse(
      AnalysisInput(
        reader: BulkDiskReader.new,
        runner: SystemProcessRunner.new,
        paths: paths,
        settings: settings,
        volume: volume,
        apps: apps,
        ruleTexts: ruleTexts,
        appData: appData,
        now: DateTime.now(),
        storeFolder: appData,
        roots: roots,
      ),
      onProgress: onProgress,
      cancel: cancel,
    ),
    run: (settings, plan, {required dryRun, required onProgress}) => Executor(
      guard: Guard(paths, appData: appData, neverTouch: settings.neverTouch),
      disk: disk,
      runner: run,
      platform: platform,
      store: store,
      home: paths.home,
    ).run(plan, dryRun: dryRun, onProgress: onProgress),
  );
}
