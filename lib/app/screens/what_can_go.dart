import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../engine/format.dart';
import '../../engine/items/item.dart';
import '../../engine/verdict/judge.dart';
import '../app_model.dart';
import '../theme.dart';
import '../widgets/buttons.dart';
import '../widgets/icon_tile.dart';
import '../widgets/panel.dart';
import '../widgets/screen_header.dart';
import '../widgets/tier_mark.dart';
import '../words.dart';
import 'item_card.dart';

/// Every thing found, and the card of the one selected.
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

  AppModel get model => widget.model;

  static const _filters = <(String, Tier?)>[
    ('All', null),
    ('Safe', Tier.t0),
    ('Likely fine', Tier.t1),
    ('Your call', Tier.t2),
    ('Not offered', Tier.notOffered),
  ];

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
    final tier = model.tierFilter;
    final category = model.categoryFilter;
    if (tier != null && j.verdict.tier != tier) return false;
    if (category != null && (j.item.candidate || j.item.category != category)) return false;
    final words = model.search.trim().toLowerCase();
    if (words.isNotEmpty) {
      return [
        j.item.title,
        j.item.ownerName,
        ...j.item.paths,
      ].any((s) => s.toLowerCase().contains(words));
    }
    // With no other choice made: what may go, and the thing that was asked for.
    return tier != null ||
        category != null ||
        j.verdict.tier != Tier.notOffered ||
        j.item.id == model.selectedId;
  }

  void _clear() {
    model.selectedId = null;
    model.filter(search: '');
  }

  void _move(List<JudgedItem> shown, JudgedItem? now, int by) {
    if (shown.isEmpty) return;
    final at = now == null ? 0 : shown.indexOf(now) + by;
    model.select(shown[at.clamp(0, shown.length - 1)].item.id);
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
                        : 'Reading the disk. The result appears here.',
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
    final selected =
        shown.where((j) => j.item.id == model.selectedId).firstOrNull ?? shown.firstOrNull;
    final bytes = shown.fold(0, (s, j) => s + j.item.bytes);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScreenHeader(
          'What can go',
          line: '${count(shown.length, 'thing')}, ${formatBytes(bytes)}',
          trailing: SizedBox(
            width: 280,
            child: TextField(
              controller: _search,
              onChanged: (text) => model.filter(
                tier: model.tierFilter,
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
            for (final (name, tier) in _filters)
              Choice(
                name,
                key: ValueKey('filter-$name'),
                selected: model.tierFilter == tier,
                onTap: () => model.filter(tier: tier, category: model.categoryFilter),
              ),
            if (model.categoryFilter case final category?)
              InputChip(
                label: Text(category),
                labelStyle: const TextStyle(fontSize: 13, color: textColor),
                backgroundColor: panelColor,
                shape: const StadiumBorder(side: BorderSide(color: lineColor)),
                deleteButtonTooltipMessage: 'Show all categories',
                deleteIcon: const Icon(Icons.close, size: 16),
                onDeleted: () => model.filter(tier: model.tierFilter),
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
                        child: _things(shown, selected),
                      ),
                      Expanded(child: ItemCard(model, selected, key: ValueKey(selected.item.id))),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _things(List<JudgedItem> shown, JudgedItem selected) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(shown, selected, 1),
      const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(shown, selected, -1),
    },
    child: Focus(
      focusNode: _list,
      child: ListView.builder(
        controller: _scroll,
        itemCount: shown.length,
        itemBuilder: (context, i) {
          final JudgedItem(:item, :verdict) = shown[i];
          final on = item.id == selected.item.id;
          return KeyedSubtree(
            key: on ? _selectedRow : null,
            child: Pressable(
              key: ValueKey('item-${item.id}'),
              selected: on,
              color: on ? panelColor : Colors.transparent,
              border: on ? const Color(0xB38B6CFF) : Colors.transparent,
              onTap: () {
                model.select(item.id);
                _list.requestFocus();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  spacing: 12,
                  children: [
                    IconTile.category(item.candidate ? 'Unrecognised' : item.category, size: 38),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                          TierMark(verdict.tier, note: verdict.reason, style: smallStyle),
                        ],
                      ),
                    ),
                    if (model.plannedAction(item) != null)
                      const Tooltip(
                        message: 'In the plan',
                        child: Icon(Icons.check_circle_outline, size: 18, color: accentTextColor),
                      ),
                    Text(
                      formatBytes(item.bytes),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
