import '../guard/fingerprint.dart';
import '../items/item.dart';
import '../verdict/judge.dart';

class PlanRow {
  PlanRow(this.item, this.action, this.prints, {this.selected = false});

  final JudgedItem item;
  final ItemAction action;
  bool selected;

  /// What each path was when the plan was made. A path that was not there has none.
  final Map<String, Fingerprint> prints;

  bool get undoable => action.method == Method.trash;
  bool get freesAtOnce => !undoable;
}

class Plan {
  Plan(this.goal, this.rows);

  /// Bytes wanted; 0 means "everything safe".
  final int goal;
  final List<PlanRow> rows;

  /// Empty what this plan put in the Trash when it has finished.
  bool emptyAtEnd = false;

  Iterable<PlanRow> get selected => rows.where((r) => r.selected);

  static int _sum(Iterable<PlanRow> rows) => rows.fold(0, (s, r) => s + r.action.bytes);

  int get selectedBytes => _sum(selected);
  int get atOnceBytes => _sum(selected.where((r) => r.freesAtOnce));
  int get afterTrashBytes => _sum(selected.where((r) => r.undoable));
  int get shortBy => goal > selectedBytes ? goal - selectedBytes : 0;

  /// Selected rows that lose something for good which does not come back by itself.
  List<PlanRow> get needSecondConfirm => [
    for (final r in selected)
      if (r.action.method == Method.emptyTrash ||
          (emptyAtEnd && r.undoable && !r.item.item.cls.replaceable))
        r,
  ];
}
