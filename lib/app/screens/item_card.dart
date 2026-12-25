import 'package:flutter/material.dart';

import '../../engine/format.dart';
import '../../engine/items/item.dart';
import '../../engine/verdict/judge.dart';
import '../app_model.dart';
import '../theme.dart';
import '../widgets/buttons.dart';
import '../widgets/icon_tile.dart';
import '../widgets/panel.dart';
import '../widgets/tier_mark.dart';
import '../words.dart';

/// Whether what [method] removes can be brought back, in a word or two.
String methodWord(Method method) => switch (method) {
  Method.trash => 'to Trash',
  Method.none => '',
  _ => 'deleted',
};

/// How to get a thing back, for the actions it has.
String wayBack(Item item) {
  final restore = item.restore;
  final toTrash = item.actions.any((a) => a.method == Method.trash);
  return [
    if (toTrash) 'Restore it from History while it is in the Trash. After that:',
    restore.text,
    if (restore.minutes > 1) 'It takes about ${restore.minutes} minutes.',
    if (restore.dataLost) 'What was in it is lost.',
  ].join(' ');
}

/// Everything known about one thing, and what can be done with it (design §7.3).
class ItemCard extends StatelessWidget {
  const ItemCard(this.model, this.judged, {super.key});
  final AppModel model;
  final JudgedItem judged;

  @override
  Widget build(BuildContext context) {
    final JudgedItem(:item, :verdict) = judged;
    final offered = verdict.tier != Tier.notOffered;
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
                  _header(item),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TierMark(verdict.tier, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(verdict.reason, style: mutedStyle),
                    ],
                  ),
                  SelectableText(item.what, style: const TextStyle(fontSize: 16)),
                  if (offered) ...[
                    Fact('If you remove it', item.consequence),
                    Fact('To get it back', wayBack(item)),
                  ],
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 4,
                    children: [
                      if (item.evidence.isNotEmpty)
                        _Fold('Evidence (${item.evidence.length})', [
                          for (final e in item.evidence)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 16,
                                children: [
                                  Expanded(flex: 3, child: SelectableText(e.fact)),
                                  Expanded(flex: 2, child: Text(e.source, style: smallStyle)),
                                ],
                              ),
                            ),
                        ]),
                      _Fold('Files (${item.paths.length})', [
                        for (final path in item.paths)
                          Row(
                            children: [
                              Expanded(
                                child: SelectableText(
                                  path.startsWith('${model.home}/')
                                      ? '~${path.substring(model.home.length)}'
                                      : path,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Show in Finder',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => model.platform.reveal(path),
                                icon: const Icon(Icons.open_in_new, size: 17),
                              ),
                            ],
                          ),
                      ]),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (offered) _actions(context, item),
        ],
      ),
    );
  }

  Widget _header(Item item) {
    final used = item.lastUsed;
    return Row(
      spacing: 14,
      children: [
        IconTile.category(item.category, size: 52),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.title, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
              Text(
                [
                  if (item.ownerName.isNotEmpty) item.ownerName,
                  classWord(item.cls),
                  if (used != null) 'last used ${ago(used, model.clock())}',
                ].join(' · '),
                style: smallStyle,
              ),
            ],
          ),
        ),
        Text(
          formatBytes(item.bytes),
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }

  Widget _actions(BuildContext context, Item item) {
    final planned = model.plannedAction(item);
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: lineColor)),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (planned != null) ...[
            const Icon(Icons.check_circle_outline, size: 20, color: accentTextColor),
            Text(
              '${planned.label} · ${formatBytes(planned.bytes)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const Text('In the plan', style: mutedStyle),
            QuietButton('Take it out', onPressed: () => model.removeFromPlan(item)),
            QuietButton('Open the plan', onPressed: () => model.go(Screen.plan)),
          ] else ...[
            const Text('Add to the plan:', style: mutedStyle),
            for (final (i, a) in item.actions.indexed)
              (i == 0 ? MainButton.new : QuietButton.new)(
                '${a.label} · ${formatBytes(a.bytes)} ${methodWord(a.method)}',
                onPressed: model.removing ? null : () => model.addToPlan(judged, a),
              ),
          ],
          QuietButton('Never touch this', onPressed: () => _protect(context, item)),
        ],
      ),
    );
  }

  Future<void> _protect(BuildContext context, Item item) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Never touch “${item.title}”?'),
        content: const Text(
          'It is never offered again and no plan can remove it. '
          'You can change this in Settings.',
        ),
        actions: [
          QuietButton('Cancel', onPressed: () => Navigator.pop(context, false)),
          MainButton('Protect it', onPressed: () => Navigator.pop(context, true)),
        ],
      ),
    );
    if (yes != true) return;
    for (final path in item.paths) {
      final why = await model.neverTouch(path);
      if (why != null) model.say(why);
    }
  }
}

/// An item's class in plain words.
String classWord(ItemClass cls) => switch (cls) {
  ItemClass.cache => 'cache',
  ItemClass.build => 'build output',
  ItemClass.download => 'can be downloaded again',
  ItemClass.state => 'the data of an app',
  ItemClass.personal => 'your own files',
  ItemClass.system => 'part of macOS',
  ItemClass.unknown => 'not identified',
};

/// A small heading and what it says.
class Fact extends StatelessWidget {
  const Fact(this.name, this.text, {super.key});
  final String name, text;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 2,
    children: [
      Text(name, style: smallStyle.copyWith(fontWeight: FontWeight.w600)),
      SelectableText(text),
    ],
  );
}

/// A heading that opens what is under it. Closed at first.
class _Fold extends StatefulWidget {
  const _Fold(this.title, this.children);
  final String title;
  final List<Widget> children;

  @override
  State<_Fold> createState() => _FoldState();
}

class _FoldState extends State<_Fold> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          expanded: _open,
          child: TextButton.icon(
            onPressed: () => setState(() => _open = !_open),
            style: const ButtonStyle(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              minimumSize: WidgetStatePropertyAll(Size(0, 34)),
              padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6)),
              foregroundColor: WidgetStatePropertyAll(accentTextColor),
              textStyle: WidgetStatePropertyAll(
                TextStyle(fontFamily: fontFamily, fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
            icon: Icon(_open ? Icons.expand_more : Icons.chevron_right, size: 19),
            label: Text(widget.title),
          ),
        ),
      ),
      if (_open)
        Padding(
          padding: const EdgeInsets.only(left: 30),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widget.children),
        ),
    ],
  );
}
