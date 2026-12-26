import 'dart:math';

import 'package:flutter/material.dart';

import '../../engine/analysis.dart';
import '../../engine/format.dart';
import '../../engine/items/item.dart';
import '../../engine/plan/solver.dart';
import '../../engine/verdict/judge.dart';
import '../app_model.dart';
import '../plain.dart';
import '../theme.dart';
import '../widgets/buttons.dart';
import '../widgets/icon_tile.dart';
import '../widgets/panel.dart';
import '../widgets/smaller_row.dart';
import '../widgets/tier_mark.dart';
import '../words.dart';

/// Everything found, by whether it can go. Categories open in place.
class OverviewGroups extends StatelessWidget {
  const OverviewGroups(this.model, this.analysis, {super.key});
  final AppModel model;
  final Analysis analysis;

  /// How many things an open category lists; the rest is one press away.
  static const _listed = 8;

  static int _sum(Iterable<JudgedItem> l) => l.fold(0, (s, j) => s + bytesOf(j));

  int _total(Tier t) => _sum(analysis.items.where((j) => j.verdict.tier == t));

  bool _isOpen(String id) => model.overviewOpen.contains(id);

  @override
  Widget build(BuildContext context) => ListView(
    key: const PageStorageKey('overview-groups'),
    children: [
      for (final tier in tierOrder(_total))
        Padding(padding: const EdgeInsets.only(bottom: 12), child: _tier(context, tier)),
      if (analysis.unreadBytes > 0)
        Text(
          '${formatBytes(analysis.unreadBytes)} more is macOS itself, or closed to this app.',
          style: smallStyle,
        ),
    ],
  );

  Widget _tier(BuildContext context, Tier tier) {
    final groups = <String, List<JudgedItem>>{};
    for (final j in analysis.items) {
      if (j.verdict.tier == tier) groups.putIfAbsent(j.item.category, () => []).add(j);
    }
    final rows = groups.entries.toList()..sort((a, b) => _sum(b.value).compareTo(_sum(a.value)));
    final all = _total(tier);
    final biggest = rows.isEmpty ? 0 : _sum(rows.first.value);
    final big = rows.where((g) => !stepsBack(_sum(g.value), biggest)).toList();
    final small = rows.skip(big.length).toList();
    final smallThings = small.expand((g) => g.value).toList();
    // What stays, and what is tiny beside the rest, is closed at first.
    final most = [Tier.t0, Tier.t1, Tier.t2].map(_total).reduce(max);
    final closed = tier == Tier.notOffered || stepsBack(all, most);
    final open = !closed || _isOpen('tier:${tier.name}');
    final smaller = 'smaller:${tier.name}';
    return Panel(
      radius: mediumRadius,
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 1,
                    children: [
                      TierMark(tier, style: headingStyle),
                      Text(
                        rows.isEmpty ? 'Nothing right now.' : tierMeans(tier),
                        style: smallStyle,
                      ),
                    ],
                  ),
                ),
                if (closed && rows.isNotEmpty)
                  QuietButton(
                    open ? 'Hide' : 'Show',
                    key: ValueKey('show-${tier.name}'),
                    onPressed: () => model.toggleOverview('tier:${tier.name}'),
                  ),
                Text(
                  formatBytes(all),
                  key: ValueKey('total-${tier.name}'),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          if (open) ...[
            for (final MapEntry(key: name, value: list) in big)
              ..._group(context, tier, name, list),
            if (small.isNotEmpty)
              SmallerRow(
                key: ValueKey('smaller-${tier.name}'),
                things: smallThings.length,
                bytes: _sum(smallThings),
                open: _isOpen(smaller),
                onTap: () => model.toggleOverview(smaller),
              ),
            if (_isOpen(smaller))
              for (final MapEntry(key: name, value: list) in small)
                ..._group(context, tier, name, list),
          ],
        ],
      ),
    );
  }

  List<Widget> _group(BuildContext context, Tier tier, String name, List<JudgedItem> list) {
    final id = 'group:${tier.name}:$name';
    final open = _isOpen(id);
    final plain = plainOf(name, tier);
    return [
      Semantics(
        expanded: open,
        child: Pressable(
          key: ValueKey('group-${tier.name}-$name'),
          radius: smallRadius,
          onTap: () => model.toggleOverview(id),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              spacing: 12,
              children: [
                IconTile.category(name, size: 34),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(plain.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(plain.what, style: smallStyle),
                    ],
                  ),
                ),
                Text(count(list.length, 'thing'), style: smallStyle),
                _bytes(context, _sum(list), FontWeight.w700),
                Icon(open ? Icons.expand_more : Icons.chevron_right, size: 20, color: mutedColor),
              ],
            ),
          ),
        ),
      ),
      if (open) _things(context, tier, name, list),
    ];
  }

  Widget _bytes(BuildContext context, int bytes, FontWeight weight) => SizedBox(
    width: MediaQuery.textScalerOf(context).scale(76),
    child: Text(
      formatBytes(bytes),
      textAlign: TextAlign.right,
      style: TextStyle(fontWeight: weight),
    ),
  );

  /// The biggest things of a category, each with a box that puts it in the plan.
  Widget _things(BuildContext context, Tier tier, String name, List<JudgedItem> list) {
    final offered = tier != Tier.notOffered;
    final things = [...list]..sort((a, b) => bytesOf(b).compareTo(bytesOf(a)));
    final toGo = things.where((j) => model.plannedAction(j.item) == null).toList();
    final after = afterwards(name, tier);
    return Padding(
      padding: const EdgeInsets.fromLTRB(46, 0, 0, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (offered && after != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
              child: Text('If they go: $after', style: smallStyle),
            ),
          for (final j in things.take(_listed)) _thing(context, tier, name, j),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (offered && toGo.isNotEmpty)
                  QuietButton(
                    toGo.length == 1
                        ? 'Add to the plan · ${formatBytes(_sum(toGo))}'
                        : 'Add all ${toGo.length} to the plan · ${formatBytes(_sum(toGo))}',
                    onPressed: model.removing ? null : () => model.addAll(toGo),
                  ),
                if (offered && toGo.length < things.length)
                  QuietButton('Open the plan', onPressed: () => model.go(Screen.plan)),
                if (things.length > _listed)
                  QuietButton(
                    'See all ${things.length}',
                    onPressed: () => model.openGroup(tier, name),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _thing(BuildContext context, Tier tier, String name, JudgedItem j) {
    final action = defaultAction(j.item);
    final planned = model.plannedAction(j.item) != null;
    return Row(
      children: [
        if (tier != Tier.notOffered && action != null)
          Checkbox(
            key: ValueKey('pick-${j.item.id}'),
            value: planned,
            semanticLabel: 'Put ${j.item.title} in the plan',
            onChanged: model.removing
                ? null
                : (on) => on! ? model.addToPlan(j, action) : model.removeFromPlan(j.item),
          ),
        Expanded(
          child: Pressable(
            key: ValueKey('thing-${j.item.id}'),
            radius: smallRadius,
            onTap: () => model.openGroup(tier, name, id: j.item.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(j.item.title),
                        Text(j.verdict.reason, style: smallStyle),
                      ],
                    ),
                  ),
                  _bytes(context, bytesOf(j), FontWeight.w600),
                  const Text('Details', style: TextStyle(fontSize: 13, color: accentTextColor)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
