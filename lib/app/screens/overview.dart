import 'package:flutter/material.dart';

import '../../engine/analysis.dart';
import '../../engine/format.dart';
import '../../engine/items/item.dart';
import '../../engine/plan/shelf.dart';
import '../app_model.dart';
import '../plain.dart';
import '../theme.dart';
import '../widgets/buttons.dart';
import '../widgets/icon_tile.dart';
import '../widgets/panel.dart';
import '../widgets/ring.dart';
import '../widgets/screen_header.dart';
import '../widgets/tier_mark.dart';
import '../words.dart';
import 'overview_groups.dart';

const _offered = [Tier.t0, Tier.t1, Tier.t2];
const _shelves = [Shelf.temporary, Shelf.forgotten, Shelf.look];

/// What fills the disk, and one button.
class Overview extends StatelessWidget {
  const Overview(this.model, {super.key});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final volume = model.volume;
    final analysis = model.analysis;
    final scanning = model.scanning;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScreenHeader(
          volume == null
              ? 'Reading the disk'
              : '${formatBytes(volume.free)} free of ${formatBytes(volume.total)}',
          line: [
            if (volume != null) 'Your target is ${formatBytes(model.target)}',
            if (analysis != null) 'last scan ${ago(analysis.finished, model.clock())}',
          ].join(' · '),
          trailing: scanning != null || analysis == null
              ? null
              : QuietButton(
                  'Scan again',
                  icon: Icons.refresh,
                  onPressed: model.removing ? null : model.scan,
                ),
        ),
        if (!model.fullDiskAccess) _AccessRow(model),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 28,
              children: [
                SizedBox(width: box.maxWidth > 1000 ? 380 : 310, child: _Hero(model)),
                Expanded(child: analysis == null ? _Welcome(model) : _results(analysis)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _results(Analysis a) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 14,
    children: [
      Row(
        spacing: 8,
        children: [
          for (final (name, view) in const [
            ('What can go', OverviewView.groups),
            ('Biggest', OverviewView.biggest),
            ('Folders', OverviewView.folders),
          ])
            Choice(
              name,
              selected: model.overviewView == view,
              onTap: () => model.showOverview(view),
            ),
        ],
      ),
      Expanded(
        child: switch (model.overviewView) {
          OverviewView.groups => OverviewGroups(model, a),
          OverviewView.biggest => _TopTen(model, a),
          OverviewView.folders => _Tree(model, a),
        },
      ),
    ],
  );
}

class _AccessRow extends StatelessWidget {
  const _AccessRow(this.model);
  final AppModel model;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Panel(
      radius: mediumRadius,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        spacing: 16,
        children: [
          const Icon(Icons.lock_outline, color: mutedColor, size: 22),
          const Expanded(
            child: Text(
              'Some folders are closed to this app, such as the Trash and the data of other apps. '
              'With Full Disk Access it can explain them too, and macOS does not ask you '
              'about one folder after another.',
            ),
          ),
          QuietButton('Open System Settings', onPressed: model.platform.openFullDiskAccessSettings),
        ],
      ),
    ),
  );
}

class _Hero extends StatelessWidget {
  const _Hero(this.model);
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final volume = model.volume;
    final totals = <Shelf, int>{};
    if (model.analysis case final a?) {
      for (final j in a.items) {
        final s = shelfOf(j, a.at);
        if (s.offered) totals[s] = (totals[s] ?? 0) + bytesOf(j);
      }
    }
    final canGo = totals.values.fold(0, (a, b) => a + b);
    final scanned = model.analysis != null;
    final nothing = scanned && canGo == 0;
    final goal = model.goal;
    return LayoutBuilder(
      builder: (context, box) => Panel(
        child: CenteredScroll(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 20,
            children: [
              if (volume != null && volume.total > 0)
                _ring(volume.used, volume.total, totals, (box.maxHeight - 310).clamp(130, 250)),
              if (scanned)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 260),
                  child: Column(
                    spacing: 6,
                    children: [
                      for (final t in _shelves)
                        Row(
                          children: [
                            Expanded(child: ShelfMark(t)),
                            Text(
                              formatBytes(totals[t] ?? 0),
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              if (nothing)
                const Text('Nothing to free was found', style: headingStyle)
              else if (scanned)
                MainButton(
                  goal > 0 ? 'Free ${formatBytes(goal)}' : 'Free everything safe',
                  large: true,
                  onPressed: model.removing ? null : () => model.prepare(goal),
                )
              else
                MainButton(
                  'Scan this Mac',
                  large: true,
                  onPressed: model.scanning != null || model.removing ? null : model.scan,
                ),
              Text(
                nothing
                    ? 'Everything that was recognised is in use or yours to keep.'
                    : scanned
                    ? 'Prepares a plan. Nothing is removed until you approve it.'
                    : 'Looks at your files and changes none. It takes about a minute.',
                style: smallStyle,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ring(int used, int total, Map<Shelf, int> totals, double size) {
    final canGo = totals.values.fold(0, (a, b) => a + b);
    final parts = formatBytes(used).split(' ');
    return Ring(
      size: size,
      figure: parts.first,
      caption: size < 200 ? '${parts.last} used' : '${parts.last} used of ${formatBytes(total)}',
      label: [
        '${formatBytes(used)} used of ${formatBytes(total)}.',
        if (canGo > 0)
          '${[for (final t in _shelves)
            if ((totals[t] ?? 0) > 0) '${shelfWord(t)}: ${formatBytes(totals[t]!)}'].join(', ')}.',
      ].join(' '),
      parts: [
        (accentColor, (used - canGo) / total),
        for (final t in _shelves) (shelfColor(t), (totals[t] ?? 0) / total),
      ],
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome(this.model);
  final AppModel model;

  @override
  Widget build(BuildContext context) => CenteredScroll(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: model.scanning != null
          ? const Text(
              'The result appears here when the scan is done.',
              style: mutedStyle,
              textAlign: TextAlign.center,
            )
          : const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              spacing: 14,
              children: [
                Text(
                  'See what fills your disk',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                Text('It finds the big things and says what each one is and who it belongs to.'),
                Text('It says what happens if a thing goes, and how to get it back.'),
                Text('It removes nothing until you have seen the plan and approved it.'),
              ],
            ),
    ),
  );
}

class _TopTen extends StatelessWidget {
  const _TopTen(this.model, this.analysis);
  final AppModel model;
  final Analysis analysis;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final rows = analysis.categories.take(10).toList();
      final columns = box.maxWidth > 620 ? 2 : 1;
      final lines = (rows.length / columns).ceil();
      const gap = 10.0, foot = 34.0;
      // The cards share the height when there is more than they need.
      final share = lines == 0 ? 0.0 : (box.maxHeight - foot - gap * (lines - 1)) / lines;
      final height = share.clamp(78.0, 118.0);
      return SingleChildScrollView(
        key: const PageStorageKey('overview-biggest'),
        child: Column(
          spacing: gap,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < rows.length; i += columns)
              IntrinsicHeight(
                child: Row(
                  spacing: gap,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var c = 0; c < columns; c++)
                      Expanded(
                        child: i + c < rows.length
                            ? _CategoryCard(model, rows[i + c], height)
                            : const SizedBox(),
                      ),
                  ],
                ),
              ),
            if (analysis.unreadBytes > 0)
              Text(
                '${formatBytes(analysis.unreadBytes)} more is macOS itself, or closed to this app.',
                style: smallStyle,
              ),
          ],
        ),
      );
    },
  );
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard(this.model, this.row, this.minHeight);
  final AppModel model;
  final CategoryRow row;
  final double minHeight;

  @override
  Widget build(BuildContext context) => Pressable(
    key: ValueKey('category-${row.name}'),
    color: panelColor,
    border: lineColor,
    onTap: () => model.openCategory(row.name),
    child: Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        spacing: 14,
        children: [
          IconTile.category(row.name),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(plainOf(row.name).name, style: headingStyle),
                Text(row.line, style: mutedStyle.copyWith(fontSize: 14, height: 1.35)),
                if (row.canGo.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Wrap(
                      spacing: 14,
                      runSpacing: 2,
                      children: [
                        for (final t in _offered)
                          if ((row.canGo[t] ?? 0) > 0)
                            TierMark(
                              t,
                              size: formatBytes(row.canGo[t]!),
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Text(
            formatBytes(row.bytes),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    ),
  );
}

/// Every folder of at least 500 MB, biggest first.
class _Tree extends StatefulWidget {
  const _Tree(this.model, this.analysis);
  final AppModel model;
  final Analysis analysis;

  @override
  State<_Tree> createState() => _TreeState();
}

class _TreeState extends State<_Tree> {
  /// What was opened or closed, kept in the model; the home folder is open at first.
  bool _isOpen(String path) =>
      widget.model.overviewOpen.contains('folder:$path') != (path == widget.model.home);

  @override
  Widget build(BuildContext context) {
    final rows = <(TreeRow, int)>[];
    void add(TreeRow r, int depth) {
      rows.add((r, depth));
      if (!_isOpen(r.path)) return;
      for (final c in r.children) {
        add(c, depth + 1);
      }
    }

    for (final r in widget.analysis.tree) {
      add(r, 0);
    }
    final unread = widget.analysis.unreadBytes;
    return Panel(
      radius: mediumRadius,
      padding: const EdgeInsets.all(8),
      child: ListView.builder(
        key: const PageStorageKey('overview-folders'),
        itemCount: rows.length + (unread > 0 ? 1 : 0),
        itemBuilder: (context, i) => i < rows.length
            ? _row(rows[i].$1, rows[i].$2)
            : _line(
                depth: 0,
                name: 'macOS, and folders this app cannot read',
                bytes: unread,
                style: mutedStyle,
              ),
      ),
    );
  }

  void _toggle(TreeRow r) => widget.model.toggleOverview('folder:${r.path}');

  Widget _row(TreeRow r, int depth) {
    final open = _isOpen(r.path);
    final canOpen = r.children.isNotEmpty;
    return Pressable(
      key: ValueKey('tree-${r.path}'),
      radius: smallRadius,
      onTap: r.itemId != null
          ? () => widget.model.openItem(r.itemId!)
          : canOpen
          ? () => _toggle(r)
          : null,
      child: _line(
        depth: depth,
        name: r.path == widget.model.home ? 'Your home folder' : r.name,
        bytes: r.bytes,
        tier: r.tier,
        lead: canOpen
            ? IconButton(
                tooltip: open ? 'Close' : 'Open',
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                onPressed: () => _toggle(r),
                icon: Icon(open ? Icons.expand_more : Icons.chevron_right, size: 20),
              )
            : null,
      ),
    );
  }

  Widget _line({
    required int depth,
    required String name,
    required int bytes,
    Tier? tier,
    Widget? lead,
    TextStyle? style,
  }) {
    final used = widget.analysis.volume.used;
    return Padding(
      padding: EdgeInsets.fromLTRB(4 + depth * 20, 3, 12, 3),
      child: Row(
        children: [
          SizedBox(width: 34, height: 30, child: lead),
          Expanded(child: Text(name, style: style)),
          if (tier != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: TierMark(tier, style: smallStyle),
            ),
          if (used > 0)
            SizedBox(
              width: 54,
              child: Text(
                '${(bytes * 100 / used).toStringAsFixed(bytes * 100 < used ? 1 : 0)}%',
                style: smallStyle,
                textAlign: TextAlign.right,
              ),
            ),
          SizedBox(
            width: 100,
            child: Text(
              formatBytes(bytes),
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
