import 'dart:math';

import '../items/item.dart';
import '../verdict/judge.dart';
import 'solver.dart';

/// The groups that things are shown in, the easiest first (design §7).
enum Shelf {
  /// Made to be used for a while: caches, build results, extra copies of projects.
  temporary,

  /// Nobody used it for [longUnused].
  forgotten,

  /// It may go, but only a person can judge.
  look,

  /// Temporary, but held by something or too new. It can go later.
  busy,

  /// Not offered.
  stays;

  bool get offered => this == temporary || this == forgotten || this == look;
}

/// When something counts as not used for a long time.
const longUnused = Duration(days: 60);

bool _isTemporary(Item i) => i.cls.replaceable || i.worktreeOf != null || i.category == 'Trash';

Shelf shelfOf(JudgedItem j, DateTime now) {
  final item = j.item;
  if (j.verdict.tier == Tier.notOffered)
    return j.verdict.later && _isTemporary(item) && item.actions.isNotEmpty
        ? Shelf.busy
        : Shelf.stays;
  if (_isTemporary(item)) return Shelf.temporary;
  final used = item.lastUsed;
  final unused = used != null && now.difference(used) >= longUnused;
  return unused || j.verdict.tier == Tier.t1 ? Shelf.forgotten : Shelf.look;
}

/// How easy it is to let go of [j] times the space that gives: the most first. The plan
/// avoids what hurts; here size counts as much, so the pain is flattened to its root.
double gain(JudgedItem j, DateTime now) {
  final action = defaultAction(j.item);
  if (action == null || action.bytes <= 0) return 0;
  final size = action.bytes / 1e9;
  return size / sqrt(painPerGb(j, action, now) * size);
}

/// What [j] would free; for a thing that stays, its size.
int bytesOf(JudgedItem j) =>
    j.verdict.tier == Tier.notOffered ? j.item.bytes : defaultAction(j.item)?.bytes ?? j.item.bytes;

/// The things of one category on one shelf.
class Group {
  Group(this.shelf, this.category, this.things) : bytes = things.fold(0, (s, j) => s + bytesOf(j));
  final Shelf shelf;
  final String category;
  final List<JudgedItem> things;
  final int bytes;

  String get id => 'group:${shelf.name}:$category';
}

/// The groups of [shelf], and the things in each: by [gain], or by size for what stays.
List<Group> groupsOf(Iterable<JudgedItem> items, Shelf shelf, DateTime now) {
  double worth(JudgedItem j) => shelf == Shelf.stays ? bytesOf(j).toDouble() : gain(j, now);
  final byCategory = <String, List<(double, JudgedItem)>>{};
  for (final j in items) {
    if (shelfOf(j, now) == shelf)
      byCategory.putIfAbsent(j.item.category, () => []).add((worth(j), j));
  }
  final groups = [
    for (final MapEntry(key: name, value: list) in byCategory.entries)
      (
        list.fold(0.0, (s, e) => s + e.$1),
        Group(shelf, name, [for (final (_, j) in list..sort((a, b) => b.$1.compareTo(a.$1))) j]),
      ),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final (_, g) in groups) g];
}
