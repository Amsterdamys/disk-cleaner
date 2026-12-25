import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/app.dart';
import 'app/app_model.dart';
import 'app/theme.dart';
import 'bridge/macos_platform.dart';
import 'engine/analysis.dart';
import 'engine/disk/bulk_disk_reader.dart';
import 'engine/execute/executor.dart';
import 'engine/guard/guard.dart';
import 'engine/kb/paths.dart';
import 'engine/platform/process_runner.dart';
import 'engine/store/store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Launcher());
}

/// Shows the window at once and the app as soon as it knows where things are.
class Launcher extends StatefulWidget {
  const Launcher({super.key});

  @override
  State<Launcher> createState() => _LauncherState();
}

class _LauncherState extends State<Launcher> {
  AppModel? _model;
  String? _problem;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    setState(() => _problem = null);
    try {
      final model = await _makeModel();
      if (!mounted) return model.dispose();
      setState(() => _model = model);
      unawaited(model.start());
    } on Object catch (e) {
      if (mounted) setState(() => _problem = '$e');
    }
  }

  @override
  Widget build(BuildContext context) => switch (_model) {
    final model? => DiskCleanerApp(model: model),
    null => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: Scaffold(
        body: WindowGround(
          child: _problem == null ? null : StartFailed(why: _problem!, onRetry: _start),
        ),
      ),
    ),
  };
}

Future<AppModel> _makeModel() async {
  const platform = MacosPlatform();
  final run = SystemProcessRunner();
  final assets = await AssetManifest.loadFromAssetBundle(rootBundle);
  final (paths, texts) = await (
    resolveUserPaths(run, Platform.environment),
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
