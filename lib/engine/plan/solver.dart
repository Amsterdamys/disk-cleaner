import '../disk/disk_reader.dart';
import '../disk/size.dart';
import '../guard/fingerprint.dart';
import '../items/item.dart';
import '../verdict/judge.dart';
import 'plan.dart';

/// 15% of the disk, rounded to 10 GB.
int defaultTarget(int diskBytes) => (diskBytes * .15 / 1e10).round() * 10000000000;

/// How much it hurts to lose a gigabyte of this (design §15.2).
double painPerGb(JudgedItem judged, ItemAction action, DateTime now) {
  final item = judged.item;
  final cls = switch (item.cls) {
    ItemClass.cache => 1,
    ItemClass.download => 2,
    ItemClass.build => 3,
    ItemClass.system => 5,
    ItemClass.state => 20,
    ItemClass.unknown => 30,
    ItemClass.personal => 50,
  };
  final limit = item.tier.when.values.map((w) => w.unusedDays).nonNulls.firstOrNull ?? 90;
  final days = item.lastUsed == null ? null : now.difference(item.lastUsed!).inDays;
  final use = switch (days) {
    _ when judged.verdict.tier == Tier.t0 => 1.0, // it comes back, used or not
    null => 2.0,
    > 365 => .5,
    final d when d >= limit => 1.0,
    _ => 3.0,
  };
  final restore = item.restore.dataLost
      ? 5
      : switch (item.restore.minutes) {
          <= 5 => 1,
          <= 30 => 2,
          _ => 3,
        };
  return cls * use * restore / (action.bytes < 1 ? 1 : action.bytes) * 1e9;
}

/// The smaller of an item's actions: the plan tries that first.
ItemAction? defaultAction(Item item) =>
    item.actions.isEmpty ? null : item.actions.reduce((a, b) => b.bytes < a.bytes ? b : a);

/// A row for everything that may go. Ticks what is safe, then what is likely fine, until
/// [goal] is reached; with no goal, everything safe. Never ticks what only a person can judge.
Plan makePlan(List<JudgedItem> items, int goal, DiskReader disk, DateTime now) {
  final rows = <Tier, List<(double, PlanRow)>>{Tier.t0: [], Tier.t1: [], Tier.t2: []};
  for (final j in items) {
    if (j.verdict.tier == Tier.notOffered || j.item.actions.isEmpty) continue;
    final action = defaultAction(j.item)!;
    rows[j.verdict.tier]!.add((painPerGb(j, action, now), makeRow(j, action, disk)));
  }
  rows[Tier.t0]!.sort((a, b) => b.$2.action.bytes.compareTo(a.$2.action.bytes));
  rows[Tier.t1]!.sort((a, b) => a.$1.compareTo(b.$1));
  rows[Tier.t2]!.sort((a, b) => a.$1.compareTo(b.$1));

  var left = goal;
  for (final tier in const [Tier.t0, Tier.t1]) {
    for (final (_, row) in rows[tier]!) {
      if (goal == 0 ? tier == Tier.t0 : left > 0) {
        row.selected = true;
        left -= row.action.bytes;
      }
    }
  }
  return Plan(goal, [
    for (final list in rows.values)
      for (final (_, row) in list) row,
  ]);
}

PlanRow makeRow(JudgedItem item, ItemAction action, DiskReader disk, {bool selected = false}) =>
    PlanRow(item, action, {
      for (final p in action.paths) p: ?Fingerprint.of(disk, p, action.sizes[p] ?? sizeOf(disk, p)),
    }, selected: selected);
