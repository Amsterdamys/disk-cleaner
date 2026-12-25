import 'dart:async';

import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/app_model.dart';
import 'app/compose.dart';
import 'app/theme.dart';
import 'bridge/scan_process.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Launcher());
}

/// Where the process that scans starts, see `macos/Runner/main.swift`.
@pragma('vm:entry-point')
void scanMain() => unawaited(ScanProcess.work());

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
      final model = await makeModel();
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
