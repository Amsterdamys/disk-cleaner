import 'package:flutter/material.dart';

import '../../engine/format.dart';
import '../../engine/items/item.dart';
import '../../engine/plan/plan.dart';
import '../app_model.dart';
import '../plain.dart';
import '../theme.dart';
import '../widgets/buttons.dart';
import '../widgets/panel.dart';
import '../widgets/ring.dart';
import '../widgets/screen_header.dart';
import '../widgets/tier_mark.dart';
import '../words.dart';
import 'item_card.dart';
import 'run_screen.dart';

/// The review before anything is removed, then the run and its result.
class PlanScreen extends StatelessWidget {
  const PlanScreen(this.model, {super.key});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    if (model.running case final running?) return RunScreen(running);
    if (model.report case final report?) return ReportScreen(model, report);
    return switch (model.plan) {
      final plan? when plan.rows.isNotEmpty => _Review(model, plan),
      _ => _NoPlan(model),
    };
  }
}

class _NoPlan extends StatelessWidget {
  const _NoPlan(this.model);
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final scanned = model.analysis != null;
    final nothing = scanned && model.analysis!.totals.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ScreenHeader('Plan'),
        Expanded(
          child: CenteredScroll(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 18,
              children: [
                Text(
                  nothing
                      ? 'Nothing to free was found.'
                      : scanned
                      ? 'There is no plan yet. It lists what would go; you approve it.'
                      : model.scanning != null
                      ? 'Reading the disk. A plan can be made when it is done.'
                      : 'The disk has not been read yet.',
                  style: mutedStyle,
                ),
                if (scanned && !nothing)
                  MainButton(
                    model.goal > 0 ? 'Free ${formatBytes(model.goal)}' : 'Free everything safe',
                    large: true,
                    onPressed: () => model.prepare(model.goal),
                  )
                else if (!scanned && model.scanning == null)
                  MainButton('Scan this Mac', large: true, onPressed: model.scan),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Review extends StatefulWidget {
  const _Review(this.model, this.plan);
  final AppModel model;
  final Plan plan;

  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  /// Groups that show each of their rows.
  final _open = <String>{};

  AppModel get model => widget.model;
  Plan get plan => widget.plan;

  static const _tiers = [
    (Tier.t0, 'comes back by itself'),
    (Tier.t1, 'not used for a long time'),
    (Tier.t2, 'you may miss these'),
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ScreenHeader(
        plan.goal > 0 ? 'Plan: free ${formatBytes(plan.goal)}' : 'Plan: free everything safe',
        line:
            '${formatBytes(plan.selectedBytes)} selected · ${_when()} · '
            'from the scan ${ago(model.analysis!.finished, model.clock())}',
      ),
      Expanded(
        child: LayoutBuilder(
          builder: (context, box) => Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 26,
            children: [
              SizedBox(width: box.maxWidth > 1000 ? 330 : 280, child: _summary()),
              Expanded(child: _rows()),
            ],
          ),
        ),
      ),
    ],
  );

  String _when() {
    if (plan.emptyAtEnd || plan.afterTrashBytes == 0) return 'free as soon as it finishes';
    if (plan.atOnceBytes == 0) return 'free when the Trash is emptied';
    return '${formatBytes(plan.atOnceBytes)} at once, '
        '${formatBytes(plan.afterTrashBytes)} when the Trash is emptied';
  }

  Widget _summary() {
    final selected = plan.selectedBytes;
    final any = plan.selected.isNotEmpty;
    final whole = plan.goal > selected ? plan.goal : selected;
    int of(Tier t) =>
        plan.selected.where((r) => r.item.verdict.tier == t).fold(0, (s, r) => s + r.action.bytes);
    final figure = formatBytes(selected).split(' ');
    final free = model.volume?.free;
    return LayoutBuilder(
      builder: (context, box) => Panel(
        child: CenteredScroll(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 18,
            children: [
              Ring(
                size: (box.maxHeight - 360).clamp(130, 210),
                figure: figure.first,
                caption: '${figure.last} selected',
                label:
                    '${formatBytes(selected)} selected'
                    '${plan.goal > 0 ? ' of ${formatBytes(plan.goal)} wanted' : ''}',
                parts: [
                  if (whole > 0)
                    for (final (t, _) in _tiers) (tierColor(t), of(t) / whole),
                ],
              ),
              if (free != null)
                Text(
                  '${formatBytes(free)} free now, ${formatBytes(free + selected)} after',
                  style: mutedStyle,
                  textAlign: TextAlign.center,
                ),
              if (plan.shortBy > 0)
                Text(
                  'Short by ${formatBytes(plan.shortBy)}. Turn on rows under “Check first”, '
                  'or set a lower target in Settings.',
                  style: smallStyle,
                  textAlign: TextAlign.center,
                ),
              MainButton(
                any ? 'Remove ${formatBytes(selected)}' : 'Nothing selected',
                large: true,
                onPressed: any ? _remove : null,
              ),
              QuietButton('Dry run', onPressed: any ? () => model.confirm(dryRun: true) : null),
              const Text(
                'A dry run checks every row and removes nothing.',
                style: smallStyle,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _remove() async {
    final asked = plan;
    final ask = asked.needSecondConfirm;
    if (ask.isNotEmpty) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('This cannot be undone'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  const Text(
                    'These are removed for good and do not come back by themselves:',
                    style: mutedStyle,
                  ),
                  for (final r in ask)
                    Row(
                      spacing: 12,
                      children: [
                        Expanded(child: Text(r.item.item.title)),
                        Text(formatBytes(r.action.bytes)),
                      ],
                    ),
                ],
              ),
            ),
          ),
          actions: [
            QuietButton('Back to the plan', onPressed: () => Navigator.pop(context, false)),
            MainButton('Remove for good', onPressed: () => Navigator.pop(context, true)),
          ],
        ),
      );
      if (yes != true) return;
    }
    // A yes counts only for the plan it was given to.
    if (!identical(model.plan, asked))
      return model.say('A new scan changed the plan. Nothing was removed; please look again.');
    await model.confirm();
  }

  Widget _rows() => ListView(
    children: [
      for (final (tier, why) in _tiers) ..._tier(tier, why),
      const SizedBox(height: 14),
      if (plan.rows.any((r) => r.undoable))
        MergeSemantics(
          child: Row(
            spacing: 12,
            children: [
              Switch(
                key: const ValueKey('empty-at-end'),
                value: plan.emptyAtEnd,
                onChanged: model.setEmptyAtEnd,
              ),
              const Expanded(
                child: Text(
                  'Empty what this plan puts in the Trash when it finishes. '
                  'Until the Trash is emptied, things in it can be restored.',
                  style: mutedStyle,
                ),
              ),
            ],
          ),
        ),
    ],
  );

  List<Widget> _tier(Tier tier, String why) {
    final rows = plan.rows.where((r) => r.item.verdict.tier == tier).toList();
    if (rows.isEmpty) return const [];
    int sum(Iterable<PlanRow> rows) => rows.fold(0, (s, r) => s + r.action.bytes);
    final on = sum(rows.where((r) => r.selected)), all = sum(rows);

    final byCategory = <String, List<PlanRow>>{};
    for (final r in rows) {
      byCategory.putIfAbsent(r.item.item.category, () => []).add(r);
    }
    final lines = [
      for (final MapEntry(key: name, value: list) in byCategory.entries)
        if (list.length > 3)
          (sum(list), _group(tier, name, list))
        else
          for (final r in list) (r.action.bytes, [_row(r)]),
    ]..sort((a, b) => b.$1.compareTo(a.$1));

    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 14, 8),
        child: Row(
          children: [
            Expanded(
              child: TierMark(
                tier,
                note: why,
                style: smallStyle.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              on == all ? formatBytes(all) : '${formatBytes(on)} of ${formatBytes(all)}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
      for (final (_, widgets) in lines) ...widgets,
    ];
  }

  List<Widget> _group(Tier tier, String name, List<PlanRow> rows) {
    final key = '${tier.name}-$name';
    final on = rows.where((r) => r.selected).length;
    final open = _open.contains(key);
    final methods = {for (final r in rows) methodWord(r.action.method)};
    return [
      _Line(
        key: ValueKey('group-$key'),
        value: on > 0,
        onChanged: (to) => model.toggleAll(rows, to),
        title: '${plainOf(name).name}: ${count(rows.length, 'thing')}',
        note: on == 0 || on == rows.length ? null : '$on of ${rows.length} selected',
        method: methods.length == 1 ? methods.single : 'deleted or to Trash',
        bytes: rows.fold(0, (s, r) => s + r.action.bytes),
        open: open,
        onTap: () => setState(() => open ? _open.remove(key) : _open.add(key)),
      ),
      if (open)
        for (final r in rows) Padding(padding: const EdgeInsets.only(left: 28), child: _row(r)),
    ];
  }

  Widget _row(PlanRow r) => _Line(
    key: ValueKey('row-${r.item.item.title}'),
    value: r.selected,
    onChanged: (to) => model.toggle(r, to),
    title: r.item.item.title,
    note: r.item.verdict.reason,
    method: methodWord(r.action.method),
    bytes: r.action.bytes,
    onTap: () => model.openItem(r.item.item.id),
  );
}

class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.value,
    required this.onChanged,
    required this.title,
    required this.note,
    required this.method,
    required this.bytes,
    required this.onTap,
    this.open,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String title, method;
  final String? note;
  final int bytes;
  final VoidCallback onTap;

  /// For a group: whether its rows are shown.
  final bool? open;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Pressable(
      radius: 12,
      color: panelColor,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 14, 4),
        child: Row(
          spacing: 12,
          children: [
            Semantics(
              label: title,
              child: Transform.scale(
                scale: .8,
                child: Switch(value: value, onChanged: onChanged),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (note != null) Text(note!, style: smallStyle),
                ],
              ),
            ),
            Text(method, style: smallStyle),
            SizedBox(
              width: MediaQuery.textScalerOf(context).scale(76),
              child: Text(
                formatBytes(bytes),
                textAlign: TextAlign.right,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            SizedBox(
              width: 18,
              child: open == null
                  ? null
                  : Icon(
                      open! ? Icons.expand_more : Icons.chevron_right,
                      size: 20,
                      color: mutedColor,
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}
