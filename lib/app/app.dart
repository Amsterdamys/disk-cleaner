import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_model.dart';
import 'screens/history.dart';
import 'screens/overview.dart';
import 'screens/plan_screen.dart';
import 'screens/settings.dart';
import 'screens/what_can_go.dart';
import 'theme.dart';
import 'widgets/buttons.dart';
import 'widgets/icon_tile.dart';
import 'widgets/panel.dart';
import 'widgets/scan_bar.dart';

class DiskCleanerApp extends StatelessWidget {
  const DiskCleanerApp({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Disk Cleaner',
    debugShowCheckedModeBanner: false,
    theme: appTheme(),
    home: Shell(model: model),
  );
}

/// The window's ground, also shown while the app starts.
class WindowGround extends StatelessWidget {
  const WindowGround({super.key, this.child});
  final Widget? child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: windowColors,
        stops: [0, .7, 1],
      ),
    ),
    child: SizedBox.expand(child: child),
  );
}

const _screens = [
  (Screen.overview, 'Overview', Icons.home_outlined, TileColor.violet),
  (Screen.whatCanGo, 'What can go', Icons.list_outlined, TileColor.lilac),
  (Screen.plan, 'Plan', Icons.check_outlined, TileColor.orchid),
  (Screen.history, 'History', Icons.history_outlined, TileColor.pink),
  (Screen.settings, 'Settings', Icons.tune_outlined, TileColor.grey),
];

const _digits = [
  LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, //
  LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5,
];

class Shell extends StatelessWidget {
  const Shell({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      for (final (i, (screen, _, _, _)) in _screens.indexed)
        SingleActivator(_digits[i], meta: true): () => model.go(screen),
      const SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true): () {
        if (model.fromOverview) model.go(Screen.overview);
      },
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        body: WindowGround(
          child: ListenableBuilder(
            listenable: model,
            builder: (context, _) => Column(
              children: [
                // The window's own buttons sit on the left of this row.
                const SizedBox(
                  height: 40,
                  child: Center(
                    child: Text(
                      'Disk Cleaner',
                      style: TextStyle(
                        color: mutedColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Sidebar(model),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(32, 18, 32, 28),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (model.problem != null) _Problem(model),
                              if (model.scanning != null) ScanBar(model),
                              Expanded(child: _screen()),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _screen() => switch (model.screen) {
    Screen.overview => Overview(model),
    Screen.whatCanGo => WhatCanGo(model),
    Screen.plan => PlanScreen(model),
    Screen.history => HistoryScreen(model),
    Screen.settings => SettingsScreen(model),
  };
}

class _Sidebar extends StatelessWidget {
  const _Sidebar(this.model);
  final AppModel model;

  @override
  Widget build(BuildContext context) => Container(
    width: 220,
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
    decoration: const BoxDecoration(
      border: Border(right: BorderSide(color: lineColor)),
    ),
    child: Column(
      spacing: 4,
      children: [
        for (final (screen, name, icon, color) in _screens)
          Pressable(
            key: ValueKey('nav-${screen.name}'),
            radius: smallRadius,
            selected: model.screen == screen,
            color: model.screen == screen ? const Color(0x478B6CFF) : Colors.transparent,
            onTap: () => model.go(screen),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(
                spacing: 10,
                children: [
                  IconTile(icon, color, size: 26),
                  Expanded(
                    child: Text(
                      name,
                      style: TextStyle(
                        color: model.screen == screen ? textColor : mutedColor,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class _Problem extends StatelessWidget {
  const _Problem(this.model);
  final AppModel model;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Panel(
      radius: mediumRadius,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        spacing: 12,
        children: [
          const Icon(Icons.info_outline, size: 20, color: failColor),
          Expanded(child: SelectableText(model.problem!)),
          IconButton(
            tooltip: 'Dismiss',
            onPressed: model.dismissProblem,
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    ),
  );
}

/// Shown when the app itself could not start.
class StartFailed extends StatelessWidget {
  const StartFailed({super.key, required this.why, required this.onRetry});
  final String why;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 16,
      children: [
        const Text('Disk Cleaner could not start', style: titleStyle),
        SelectableText(why, style: mutedStyle),
        MainButton('Try again', onPressed: onRetry),
      ],
    ),
  );
}
