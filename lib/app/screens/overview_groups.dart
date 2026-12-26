import 'dart:math';

import 'package:flutter/material.dart';

import '../../engine/analysis.dart';
import '../../engine/format.dart';
import '../../engine/plan/shelf.dart';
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

/// Everything found, the easiest and biggest first. Categories open in place.
class OverviewGroups extends StatelessWidget {
  const OverviewGroups(this.model, this.analysis, {super.key});
  final AppModel model;
  final Analysis analysis;

  /// How many things an open category lists; the rest is one press away.
  static const _listed = 8;

  bool _isOpen(String id) => model.overviewOpen.contains(id);

  @override
  Widget build(BuildContext context) {
    final groups = {for (final s in Shelf.values) s: groupsOf(analysis.items, s, analysis.at)};
    int total(Shelf s) => groups[s]!.fold(0, (n, g) => n + g.bytes);
    // What cannot go now, and what is tiny beside the rest, is closed at first.
    final most = Shelf.values.where((s) => s.offered).map(total).reduce(max);
    return ListView(
      key: const PageStorageKey('overview-groups'),
      children: [
        for (final s in shelfOrder(total))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _shelf(
              context,
              s,
              groups[s]!,
              total(s),
              closed: !s.offered || stepsBack(total(s), most),
            ),
          ),
        if (analysis.unreadBytes > 0)
          Text(
            '${formatBytes(analysis.unreadBytes)} more is macOS itself, or closed to this app.',
            style: smallStyle,
          ),
      ],
    );
  }

  Widget _shelf(
    BuildContext context,
    Shelf shelf,
    List<Group> groups,
    int all, {
    required bool closed,
  }) {
    final (big, small) = bigAndSmall(groups);
    final open = !closed || _isOpen('shelf:${shelf.name}');
    final smaller = 'smaller:${shelf.name}';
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
                      ShelfMark(shelf, style: headingStyle),
                      Text(
                        groups.isEmpty ? 'Nothing right now.' : shelfMeans(shelf),
                        style: smallStyle,
                      ),
                    ],
                  ),
                ),
                if (closed && groups.isNotEmpty)
                  QuietButton(
                    open ? 'Hide' : 'Show',
                    key: ValueKey('show-${shelf.name}'),
                    onPressed: () => model.toggleOverview('shelf:${shelf.name}'),
                  ),
                Text(
                  formatBytes(all),
                  key: ValueKey('total-${shelf.name}'),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          if (open) ...[
            for (final g in big) ..._group(context, g),
            if (small.isNotEmpty)
              SmallerRow(
                key: ValueKey('smaller-${shelf.name}'),
                things: small.fold(0, (n, g) => n + g.things.length),
                bytes: small.fold(0, (n, g) => n + g.bytes),
                open: _isOpen(smaller),
                onTap: () => model.toggleOverview(smaller),
              ),
            if (_isOpen(smaller))
              for (final g in small) ..._group(context, g),
          ],
        ],
      ),
    );
  }

  List<Widget> _group(BuildContext context, Group group) {
    final Group(:id, :shelf, category: name, :things, :bytes) = group;
    final open = _isOpen(id);
    final plain = plainOf(name, shelf);
    return [
      Semantics(
        expanded: open,
        child: Pressable(
          key: ValueKey('group-${shelf.name}-$name'),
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
                Text(count(things.length, 'thing'), style: smallStyle),
                _bytes(context, bytes, FontWeight.w700),
                Icon(open ? Icons.expand_more : Icons.chevron_right, size: 20, color: mutedColor),
              ],
            ),
          ),
        ),
      ),
      if (open) _things(context, group),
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

  /// The first things of a category, each with a box that puts it in the plan.
  Widget _things(BuildContext context, Group group) {
    final Group(:shelf, category: name, :things) = group;
    final offered = shelf.offered;
    int sum(Iterable<JudgedItem> l) => l.fold(0, (s, j) => s + bytesOf(j));
    final toGo = things.where((j) => model.plannedAction(j.item) == null).toList();
    final after = afterwards(name, shelf);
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
          for (final j in things.take(_listed)) _thing(context, shelf, name, j),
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
                        ? 'Add to the plan · ${formatBytes(sum(toGo))}'
                        : 'Add all ${toGo.length} to the plan · ${formatBytes(sum(toGo))}',
                    onPressed: model.removing ? null : () => model.addAll(toGo),
                  ),
                if (offered && toGo.length < things.length)
                  QuietButton('Open the plan', onPressed: () => model.go(Screen.plan)),
                if (things.length > _listed)
                  QuietButton(
                    'See all ${things.length}',
                    onPressed: () => model.openGroup(shelf, name),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _thing(BuildContext context, Shelf shelf, String name, JudgedItem j) {
    final action = defaultAction(j.item);
    final planned = model.plannedAction(j.item) != null;
    return Row(
      children: [
        if (shelf.offered && action != null)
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
            onTap: () => model.openGroup(shelf, name, id: j.item.id),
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
                        Text(whyHere(j, analysis.at), style: smallStyle),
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
