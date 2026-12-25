import 'package:flutter/material.dart';

import '../../engine/format.dart';
import '../../engine/items/item.dart';
import '../../engine/store/store.dart';
import '../app_model.dart';
import '../theme.dart';
import '../widgets/buttons.dart';
import '../widgets/panel.dart';
import '../widgets/screen_header.dart';
import '../words.dart';

/// Every removal, and the way back.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen(this.model, {super.key});
  final AppModel model;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  /// What went wrong with a restore, by entry.
  final _problems = <int?, String>{};
  int? _busy;

  AppModel get model => widget.model;

  @override
  Widget build(BuildContext context) {
    final all = model.history;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScreenHeader(
          'History',
          line: all.isEmpty ? null : 'What was removed, why, and how to get it back',
        ),
        if (model.store.notSaved case final why?)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(why, style: mutedStyle),
          ),
        Expanded(
          child: all.isEmpty
              ? const CenteredScroll(child: Text('Nothing has been removed yet', style: mutedStyle))
              : ListView.builder(
                  itemCount: all.length,
                  itemBuilder: (context, i) => _entry(all[i]),
                ),
        ),
      ],
    );
  }

  Future<void> _restore(HistoryEntry e, List<String> paths) async {
    setState(() {
      _busy = e.id;
      _problems.remove(e.id);
    });
    for (final path in paths) {
      // The entry changes with every path that is back.
      final now = model.history.firstWhere((h) => h.id == e.id, orElse: () => e);
      final why = await model.restore(now, path);
      if (why != null) _problems[e.id] = 'Could not restore it: $why';
    }
    if (mounted) setState(() => _busy = null);
  }

  Widget _entry(HistoryEntry e) {
    final inTrash = [
      for (final path in e.trashed.keys)
        if (model.canRestore(e, path)) path,
    ];
    final restored = e.trashed.isNotEmpty && e.restored.containsAll(e.trashed.keys);
    final toTrash = e.method == Method.trash;
    final back = restored
        ? null
        : inTrash.isNotEmpty
        ? 'It is in the Trash and can be restored.'
        : [
            if (toTrash && e.error == null) 'No longer in the Trash.',
            if (e.restore.isNotEmpty) 'To get it back: ${e.restore}',
          ].join(' ');
    final problem = _problems[e.id] ?? e.error;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        radius: mediumRadius,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        child: Row(
          spacing: 18,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(e.title, style: headingStyle),
                  Text(
                    [
                      _capital(ago(e.time, model.clock())),
                      toTrash ? 'Moved to the Trash' : 'Deleted',
                      e.reason,
                    ].where((s) => s.isNotEmpty).join(' · '),
                    style: smallStyle,
                  ),
                  if (back != null && back.isNotEmpty) Text(back, style: smallStyle),
                  if (problem != null) Text(problem, style: smallStyle.copyWith(color: failColor)),
                ],
              ),
            ),
            Text(
              formatBytes(toTrash ? e.expected : e.freed),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            if (restored)
              const Text('Restored', style: mutedStyle)
            else if (inTrash.isNotEmpty)
              QuietButton(
                'Restore',
                icon: Icons.undo,
                onPressed: _busy != null || model.removing ? null : () => _restore(e, inTrash),
              ),
          ],
        ),
      ),
    );
  }

  static String _capital(String s) => s[0].toUpperCase() + s.substring(1);
}
