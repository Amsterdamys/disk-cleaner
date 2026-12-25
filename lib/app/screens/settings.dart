import 'package:flutter/material.dart';

import '../app_model.dart';
import '../theme.dart';
import '../widgets/buttons.dart';
import '../widgets/panel.dart';
import '../widgets/screen_header.dart';

const _gb = 1000000000;
const _step = 10 * _gb;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen(this.model, {super.key});
  final AppModel model;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _path = TextEditingController();
  String? _refused;

  AppModel get model => widget.model;

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  Future<void> _add(String path) async {
    if (path.trim().isEmpty) return;
    final why = await model.neverTouch(path);
    if (!mounted) return;
    setState(() => _refused = why);
    if (why == null) _path.clear();
  }

  Future<void> _choose() async {
    final path = await model.platform.chooseFolder();
    if (path != null) await _add(path);
  }

  void _target(int by) {
    // From a target between two steps, to the next step.
    final now = model.target;
    final to = by > 0 ? (now ~/ _step + 1) * _step : ((now - 1) ~/ _step) * _step;
    final disk = model.volume?.total ?? 0;
    if (to < _step || to >= disk) return;
    model.saveSettings(model.settings.copyWith(targetBytes: to));
  }

  @override
  Widget build(BuildContext context) {
    final s = model.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScreenHeader(
          'Settings',
          line: model.needsScan ? 'Scan again to use the new settings' : null,
          trailing: model.needsScan && model.scanning == null
              ? QuietButton('Scan again', icon: Icons.refresh, onPressed: model.scan)
              : null,
        ),
        if (model.store.notSaved case final why?)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(why, style: mutedStyle),
          ),
        Expanded(
          child: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 30,
                    children: [
                      _Setting(
                        'Free space to keep',
                        'The Free button on the overview prepares a plan that reaches it.',
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 6,
                          children: [
                            IconButton(
                              tooltip: 'Less free space',
                              onPressed: () => _target(-1),
                              icon: const Icon(Icons.remove),
                            ),
                            Text('${model.target ~/ _gb} GB', style: headingStyle),
                            IconButton(
                              tooltip: 'More free space',
                              onPressed: () => _target(1),
                              icon: const Icon(Icons.add),
                            ),
                          ],
                        ),
                      ),
                      _Setting(
                        'Idle after',
                        'Projects and devices not used for this long may be offered.',
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final days in const [30, 60, 90, 180, 365])
                              Choice(
                                days == 365 ? '1 year' : '$days days',
                                selected: s.staleDays == days,
                                onTap: () => model.saveSettings(s.copyWith(staleDays: days)),
                              ),
                          ],
                        ),
                      ),
                      _Setting(
                        'Show unknown things from',
                        'Things no rule recognises are listed only when they are at least this big.',
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final (name, bytes) in const [
                              ('500 MB', _gb ~/ 2),
                              ('1 GB', _gb),
                              ('2 GB', 2 * _gb),
                              ('5 GB', 5 * _gb),
                            ])
                              Choice(
                                name,
                                selected: s.candidateBytes == bytes,
                                onTap: () => model.saveSettings(s.copyWith(candidateBytes: bytes)),
                              ),
                          ],
                        ),
                      ),
                      _never(s.neverTouch),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _never(List<String> paths) => _Setting(
    'Never touch',
    'These folders, and all that is in them, are never offered and never removed. '
        'Keys, passwords, mail and settings are always protected.',
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        for (final path in paths)
          Row(
            children: [
              Expanded(
                child: Text(
                  path.startsWith('${model.home}/')
                      ? '~${path.substring(model.home.length)}'
                      : path,
                ),
              ),
              IconButton(
                tooltip: 'Take off the list',
                visualDensity: VisualDensity.compact,
                onPressed: () => model.stopProtecting(path),
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
        const SizedBox(height: 2),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: TextField(
                controller: _path,
                onSubmitted: _add,
                decoration: const InputDecoration(hintText: 'A folder, such as ~/Pictures'),
              ),
            ),
            QuietButton('Add', onPressed: () => _add(_path.text)),
            QuietButton('Choose a folder', onPressed: _choose),
          ],
        ),
        if (_refused != null) Text(_refused!, style: smallStyle.copyWith(color: failColor)),
      ],
    ),
  );
}

class _Setting extends StatelessWidget {
  const _Setting(this.name, this.why, this.control);
  final String name, why;
  final Widget control;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(name, style: headingStyle),
      Text(why, style: smallStyle),
      const SizedBox(height: 10),
      Align(alignment: Alignment.centerLeft, child: control),
    ],
  );
}
