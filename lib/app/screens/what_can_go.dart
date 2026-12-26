import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
import '../widgets/screen_header.dart';
import '../widgets/smaller_row.dart';
import '../widgets/tier_mark.dart';
import '../words.dart';
import 'item_card.dart';

/// The line that stands for the smaller things of a shelf.
class _Smaller {
  _Smaller(this.shelf, this.groups, this.open);
  final Shelf shelf;
  final List<Group> groups;
  final bool open;
}

/// Every thing found, in groups, and the card of the one selected.
class WhatCanGo extends StatefulWidget {
  const WhatCanGo(this.model, {super.key});
  final AppModel model;

  @override
  State<WhatCanGo> createState() => _WhatCanGoState();
}

class _WhatCanGoState extends State<WhatCanGo> {
  late final _search = TextEditingController(text: model.search);
  final _list = FocusNode(debugLabel: 'things');
  final _scroll = ScrollController();
  final _selectedRow = GlobalKey();

  /// Groups that show their things.
  final _open = <String>{};

  /// Shelves that show their smaller things.
  final _smaller = <Shelf>{};

  AppModel get model => widget.model;

  @override
  void didUpdateWidget(WhatCanGo old) {
    super.didUpdateWidget(old);
    if (_search.text != model.search) _search.text = model.search;
  }

  @override
  void dispose() {
    _search.dispose();
    _list.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool _matches(JudgedItem j) {
    final shelf = model.shelfFilter;
    final on = shelfOf(j, model.analysis!.at);
    final category = model.categoryFilter;
    if (shelf != null && on != shelf) return false;
    if (category != null && j.item.category != category) return false;
    final words = model.search.trim().toLowerCase();
    if (words.isNotEmpty) {
      return [
        j.item.title,
        j.item.ownerName,
        ...j.item.paths,
      ].any((s) => s.toLowerCase().contains(words));
    }
    // With no other choice made: what may go, and the thing that was asked for.
    return shelf != null || category != null || on.offered || j.item.id == model.selectedId;
  }

  void _clear() {
    model.selectedId = null;
    model.filter(search: '');
  }

  /// The rows of the list: a [Shelf] as a heading, a [Group], a thing, or [_Smaller].
  List<Object> _entries(List<JudgedItem> shown) {
    final out = <Object>[];
    final searching = model.search.trim().isNotEmpty;
    final now = model.analysis!.at;
    final all = {for (final s in Shelf.values) s: groupsOf(shown, s, now)};
    for (final shelf in shelfOrder((s) => all[s]!.fold(0, (n, g) => n + g.bytes))) {
      final groups = all[shelf]!;
      if (groups.isEmpty) continue;
      out.add(shelf);
      final (big, small) = searching ? (groups, const <Group>[]) : bigAndSmall(groups);
      bool selected(Group g) =>
          g.id == model.selectedId || g.things.any((j) => j.item.id == model.selectedId);
      final showSmall = _smaller.contains(shelf) || small.any(selected);
      for (final g in [...big, ...small]) {
        if (small.isNotEmpty && identical(g, small.first)) {
          out.add(_Smaller(shelf, small, showSmall));
          if (!showSmall) break;
        }
        if (g.things.length == 1) {
          out.add(g.things.single);
          continue;
        }
        out.add(g);
        if (searching ||
            groups.length == 1 && model.categoryFilter != null ||
            _open.contains(g.id) ||
            g.things.any((j) => j.item.id == model.selectedId))
          out.addAll(g.things);
      }
    }
    return out;
  }

  static String? _id(Object entry) => switch (entry) {
    final Group g => g.id,
    final JudgedItem j => j.item.id,
    _ => null,
  };

  void _move(List<Object> entries, Object? now, int by) {
    final rows = entries.where((e) => _id(e) != null).toList();
    if (rows.isEmpty) return;
    final at = now == null ? 0 : rows.indexOf(now) + by;
    model.select(_id(rows[at.clamp(0, rows.length - 1)])!);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _selectedRow.currentContext;
      if (row != null && row.mounted)
        Scrollable.ensureVisible(row, alignment: .5, duration: const Duration(milliseconds: 100));
    });
  }

  @override
  Widget build(BuildContext context) {
    final analysis = model.analysis;
    if (analysis == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ScreenHeader('What can go'),
          Expanded(
            child: CenteredScroll(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 18,
                children: [
                  Text(
                    model.scanning == null
                        ? 'The disk has not been read yet.'
                        : 'The result appears here when the scan is done.',
                    style: mutedStyle,
                  ),
                  if (model.scanning == null)
                    MainButton('Scan this Mac', large: true, onPressed: model.scan),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final shown = analysis.items.where(_matches).toList();
    final entries = _entries(shown);
    final rows = entries.where((e) => _id(e) != null);
    final selected = rows.where((e) => _id(e) == model.selectedId).firstOrNull ?? rows.firstOrNull;
    final bytes = shown.fold(0, (s, j) => s + bytesOf(j));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (model.fromOverview)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: QuietButton(
                'Back to Overview',
                icon: Icons.arrow_back,
                onPressed: () => model.go(Screen.overview),
              ),
            ),
          ),
        ScreenHeader(
          'What can go',
          line: '${count(shown.length, 'thing')}, ${formatBytes(bytes)}',
          trailing: SizedBox(
            width: 280,
            child: TextField(
              controller: _search,
              onChanged: (text) => model.filter(
                shelf: model.shelfFilter,
                category: model.categoryFilter,
                search: text,
              ),
              decoration: const InputDecoration(
                hintText: 'Search name, owner or path',
                prefixIcon: Icon(Icons.search, size: 19, color: mutedColor),
              ),
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final shelf in const [null, ...Shelf.values])
              Choice(
                shelf == null ? 'All' : shelfWord(shelf),
                key: ValueKey('filter-${shelf?.name ?? 'all'}'),
                selected: model.shelfFilter == shelf,
                onTap: () => model.filter(shelf: shelf, category: model.categoryFilter),
              ),
            if (model.categoryFilter case final category?)
              Tooltip(
                message: 'Show all categories',
                child: TextButton.icon(
                  onPressed: () => model.filter(shelf: model.shelfFilter),
                  style: const ButtonStyle(
                    minimumSize: WidgetStatePropertyAll(Size(0, 34)),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                    shape: WidgetStatePropertyAll(
                      StadiumBorder(side: BorderSide(color: lineColor)),
                    ),
                    foregroundColor: WidgetStatePropertyAll(textColor),
                    textStyle: WidgetStatePropertyAll(
                      TextStyle(fontFamily: fontFamily, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(Icons.close, size: 16),
                  label: Text(plainOf(category).name),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Expanded(
          child: selected == null
              ? CenteredScroll(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 16,
                    children: [
                      const Text('Nothing matches', style: headingStyle),
                      QuietButton('Show everything', onPressed: _clear),
                    ],
                  ),
                )
              : LayoutBuilder(
                  builder: (context, box) => Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 22,
                    children: [
                      SizedBox(
                        width: box.maxWidth > 1000 ? 460 : 330,
                        child: _things(entries, selected),
                      ),
                      Expanded(
                        child: switch (selected) {
                          final Group g => _GroupCard(model, g, key: ValueKey('card-${g.id}')),
                          final JudgedItem j => ItemCard(model, j, key: ValueKey(j.item.id)),
                          _ => const SizedBox(),
                        },
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _things(List<Object> entries, Object selected) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(entries, selected, 1),
      const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(entries, selected, -1),
    },
    child: Focus(
      focusNode: _list,
      child: ListView.builder(
        controller: _scroll,
        itemCount: entries.length,
        itemBuilder: (context, i) {
          final entry = entries[i];
          final on = identical(entry, selected);
          return KeyedSubtree(
            key: on ? _selectedRow : null,
            child: switch (entry) {
              final Shelf s => _heading(s),
              final _Smaller s => _smallerRow(s),
              final Group g => _groupRow(g, on, entries.elementAtOrNull(i + 1) == g.things.first),
              final JudgedItem j => _thing(j, on, _inGroup(entries, i)),
              _ => const SizedBox(),
            },
          );
        },
      ),
    ),
  );

  static bool _inGroup(List<Object> entries, int at) {
    final j = entries[at] as JudgedItem;
    for (var i = at - 1; i >= 0; i--) {
      if (entries[i] case final Group g) return g.things.contains(j);
      if (entries[i] is Shelf || entries[i] is _Smaller) return false;
    }
    return false;
  }

  Widget _smallerRow(_Smaller s) => SmallerRow(
    key: ValueKey('smaller-${s.shelf.name}'),
    things: s.groups.fold(0, (n, g) => n + g.things.length),
    bytes: s.groups.fold(0, (n, g) => n + g.bytes),
    open: s.open,
    onTap: () {
      setState(() => s.open ? _smaller.remove(s.shelf) : _smaller.add(s.shelf));
      // The selected one would keep the line open.
      final id = model.selectedId;
      if (s.open && s.groups.any((g) => g.id == id || g.things.any((j) => j.item.id == id))) {
        model.selectedId = null;
      }
    },
  );

  Widget _heading(Shelf shelf) => Padding(
    key: ValueKey('heading-${shelf.name}'),
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ShelfMark(shelf, style: headingStyle),
        Text(shelfMeans(shelf), style: smallStyle),
      ],
    ),
  );

  Widget _groupRow(Group g, bool on, bool open) => _row(
    key: ValueKey(g.id),
    on: on,
    onTap: () {
      // A second click closes it again.
      if (open && on) {
        setState(() => _open.remove(g.id));
      } else {
        setState(() => _open.add(g.id));
      }
      model.select(g.id);
      _list.requestFocus();
    },
    icon: IconTile.category(g.category, size: 38),
    title: plainOf(g.category).name,
    under: Text(count(g.things.length, 'thing'), style: smallStyle),
    planned: g.things.every((j) => model.plannedAction(j.item) != null),
    bytes: g.bytes,
    end: Icon(open ? Icons.expand_more : Icons.chevron_right, size: 20, color: mutedColor),
  );

  Widget _thing(JudgedItem j, bool on, bool inGroup) => Padding(
    padding: EdgeInsets.only(left: inGroup ? 22 : 0),
    child: _row(
      key: ValueKey('item-${j.item.id}'),
      on: on,
      onTap: () {
        model.select(j.item.id);
        _list.requestFocus();
      },
      icon: inGroup ? null : IconTile.category(j.item.category, size: 38),
      title: j.item.title,
      under: Text(whyHere(j, model.analysis!.at), style: smallStyle),
      planned: model.plannedAction(j.item) != null,
      bytes: j.item.bytes,
    ),
  );

  Widget _row({
    required Key key,
    required bool on,
    required VoidCallback onTap,
    required Widget? icon,
    required String title,
    required Widget under,
    required bool planned,
    required int bytes,
    Widget? end,
  }) => Pressable(
    key: key,
    selected: on,
    color: on ? panelColor : Colors.transparent,
    border: on ? const Color(0xB38B6CFF) : Colors.transparent,
    onTap: onTap,
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: icon == null ? 6 : 10),
      child: Row(
        spacing: 12,
        children: [
          ?icon,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                under,
              ],
            ),
          ),
          if (planned)
            const Tooltip(
              message: 'In the plan',
              child: Icon(Icons.check_circle_outline, size: 18, color: accentTextColor),
            ),
          Text(
            formatBytes(bytes),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          ?end,
        ],
      ),
    ),
  );
}

/// What a group is, whether it can go, and all of it at once into the plan.
class _GroupCard extends StatelessWidget {
  const _GroupCard(this.model, this.group, {super.key});
  final AppModel model;
  final Group group;

  @override
  Widget build(BuildContext context) {
    final Group(:shelf, :category, :things, :bytes) = group;
    final plain = plainOf(category, shelf);
    final offered = shelf.offered;
    final toGo = things.where((j) => model.plannedAction(j.item) == null).toList();
    final toGoBytes = toGo.fold(0, (s, j) => s + (defaultAction(j.item)?.bytes ?? 0));
    final after = {for (final j in things) j.item.consequence};
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  Row(
                    spacing: 14,
                    children: [
                      IconTile.category(category, size: 52),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              plain.name,
                              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
                            ),
                            Text(count(things.length, 'thing'), style: smallStyle),
                          ],
                        ),
                      ),
                      Text(
                        formatBytes(bytes),
                        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  Text(plain.what, style: const TextStyle(fontSize: 16)),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      ShelfMark(shelf, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(shelfMeans(shelf), style: mutedStyle),
                    ],
                  ),
                  if (offered)
                    Fact(
                      'If you remove them',
                      afterwards(category, shelf) ??
                          (after.length == 1
                              ? after.single
                              : 'It differs. Open one on the left to see what happens.'),
                    ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Easiest and biggest first',
                        style: smallStyle.copyWith(fontWeight: FontWeight.w600),
                      ),
                      for (final j in things.take(8))
                        Pressable(
                          radius: smallRadius,
                          onTap: () => model.select(j.item.id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 6),
                            child: Row(
                              spacing: 12,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(j.item.title),
                                      Text(whyHere(j, model.analysis!.at), style: smallStyle),
                                    ],
                                  ),
                                ),
                                Text(formatBytes(j.item.bytes)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (offered)
            Container(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: lineColor)),
              ),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (toGo.isNotEmpty)
                    MainButton(
                      'Add all ${toGo.length} to the plan · ${formatBytes(toGoBytes)}',
                      onPressed: model.removing ? null : () => model.addAll(toGo),
                    )
                  else ...[
                    const Icon(Icons.check_circle_outline, size: 20, color: accentTextColor),
                    const Text('All in the plan', style: mutedStyle),
                  ],
                  if (toGo.length < things.length) ...[
                    QuietButton('Take them out', onPressed: () => model.removeAll(things)),
                    QuietButton('Open the plan', onPressed: () => model.go(Screen.plan)),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
