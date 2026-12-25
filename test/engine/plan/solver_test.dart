import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/kb/rule.dart';
import 'package:disk_cleaner/engine/plan/plan.dart';
import 'package:disk_cleaner/engine/plan/solver.dart';
import 'package:disk_cleaner/engine/verdict/judge.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/items.dart';
import '../../support/kb.dart';
import '../../support/recognise.dart';

void main() {
  Plan plan(List<JudgedItem> items, num goal, [FakeDisk? disk]) =>
      makePlan(items, (goal * gb).round(), disk ?? FakeDisk(), now);
  List<String> ticked(Plan p) => [
    for (final r in p.rows)
      if (r.selected) r.item.item.title,
  ];

  final state = item(
    'phone',
    size: 4,
    cls: ItemClass.state,
    lastUsed: daysAgo(100),
    tier: const TierRule(Tier.t2, {Tier.t1: TierWhen(unusedDays: 90)}),
    restore: const RestoreInfo('Make it again.', minutes: 2, dataLost: true),
  );

  test('takes T0 biggest first and stops at the goal', () {
    final p = plan([
      judged(item('a', size: 1), Tier.t0),
      judged(item('b', size: 5), Tier.t0),
      judged(item('c', size: 3), Tier.t0),
    ], 7);
    expect(ticked(p), ['b', 'c']);
    expect(p.rows.map((r) => r.item.item.title), ['b', 'c', 'a']);
    expect([p.selectedBytes, p.shortBy], [8 * gb, 0]);
  });

  test('then T1 by pain per GB', () {
    final build = item('build', size: 4, cls: ItemClass.build, lastUsed: daysAgo(100));
    final p = plan([judged(state, Tier.t1), judged(build, Tier.t1), judged(item('a'), Tier.t0)], 5);
    expect(ticked(p), ['a', 'build']);
  });

  test('never ticks T2 and reports the gap', () {
    final p = plan([judged(item('a'), Tier.t0), judged(item('b', size: 50), Tier.t2)], 10);
    expect(ticked(p), ['a']);
    expect(p.shortBy, 9 * gb);
    expect(p.rows, hasLength(2));
  });

  test('what is not offered is not in the plan', () {
    expect(plan([judged(item('a'), Tier.notOffered)], 10).rows, isEmpty);
  });

  test('with no goal: everything safe and nothing else', () {
    final p = plan([
      judged(item('a'), Tier.t0),
      judged(item('b', size: 2), Tier.t0),
      judged(state, Tier.t1),
    ], 0);
    expect(ticked(p), ['b', 'a']);
  });

  test('one action per item, the smaller first', () {
    ItemAction act(String id, int size) => ItemAction(
      id: id,
      label: id,
      method: Method.trash,
      paths: ['/h/code/$id'],
      bytes: size * gb,
    );
    final i = item(
      'phone',
      size: 5,
      cls: ItemClass.state,
      actions: [act('delete', 5), act('wipe', 4)],
    );
    final p = plan([judged(i, Tier.t1)], 10);
    expect(p.rows.single.action.id, 'wipe');
  });

  test('pain numbers', () {
    double pain(Item i) => painPerGb(judged(i, Tier.t1), i.actions.single, now);
    expect(pain(state), closeTo(25, .01)); // 20 × 1 × 5 / 4 GB
    expect(pain(item('a', lastUsed: daysAgo(400))), closeTo(.5, .01));
    expect(pain(item('a', lastUsed: daysAgo(10))), closeTo(3, .01));
    expect(pain(item('a')), closeTo(2, .01));
    expect(
      pain(
        item(
          'a',
          cls: ItemClass.build,
          lastUsed: daysAgo(100),
          restore: const RestoreInfo('x', minutes: 20),
        ),
      ),
      closeTo(6, .01),
    );
    expect(
      pain(
        item(
          'a',
          cls: ItemClass.download,
          lastUsed: daysAgo(100),
          restore: const RestoreInfo('x', minutes: 60),
        ),
      ),
      closeTo(6, .01),
    );
  });

  test('splits at once and after Trash', () {
    final p = plan([judged(item('a', size: 2), Tier.t0), judged(state, Tier.t1)], 6);
    expect([p.atOnceBytes, p.afterTrashBytes, p.selectedBytes], [2 * gb, 4 * gb, 6 * gb]);
    expect(p.rows.map((r) => r.undoable), [false, true]);
  });

  test('second confirmation', () {
    final trash = item(
      'Trash',
      cls: ItemClass.personal,
      method: Method.emptyTrash,
      paths: ['/h/.Trash'],
    );
    final unknown = item('odd', cls: ItemClass.unknown);
    final p = plan([
      judged(item('a'), Tier.t0),
      judged(state, Tier.t1),
      judged(trash, Tier.t1),
      judged(unknown, Tier.t2),
    ], 100);
    List<String> asked() => p.needSecondConfirm.map((r) => r.item.item.title).toList();
    expect(asked(), ['Trash']);
    p.emptyAtEnd = true;
    expect(asked(), unorderedEquals(['phone', 'Trash']));
    p.rows.last.selected = true;
    expect(asked(), unorderedEquals(['phone', 'Trash', 'odd']));
  });

  test('remembers what each path was', () {
    final d = FakeDisk()..file('/h/code/a/x', 1 * gb);
    final p = plan(
      [
        judged(item('a', paths: ['/h/code/a', '/h/code/gone']), Tier.t0),
      ],
      1,
      d,
    );
    expect(p.rows.single.prints.keys, ['/h/code/a']);
    expect(p.rows.single.prints['/h/code/a']!.bytes, 1 * gb);
  });

  test('target', () {
    expect(defaultTarget(494000000000), 70000000000);
    expect(defaultTarget(1000000000000), 150000000000);
  });
}
