import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/kb/rule.dart';
import 'package:disk_cleaner/engine/plan/shelf.dart';
import 'package:disk_cleaner/engine/verdict/judge.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/items.dart';
import '../../support/recognise.dart';

void main() {
  DateTime ago(int days) => now.subtract(Duration(days: days));
  Shelf shelf(Item i, Tier tier) => shelfOf(judged(i, tier), now);

  test('what was made for a while is temporary, however lately it was used', () {
    for (final cls in [ItemClass.cache, ItemClass.build, ItemClass.download]) {
      expect(
        shelf(item('x', cls: cls, lastUsed: now), Tier.t2),
        Shelf.temporary,
        reason: '$cls',
      );
      expect(shelf(item('x', cls: cls, lastUsed: ago(300)), Tier.t0), Shelf.temporary);
    }
    expect(shelf(item('x', cls: ItemClass.state, category: 'Trash'), Tier.t1), Shelf.temporary);
  });

  test('an extra copy of a project is temporary, also with files only in it', () {
    final copy = item('x', cls: ItemClass.state, worktreeOf: '/h/code/shop');
    expect(shelf(copy, Tier.t2), Shelf.temporary);
  });

  test('what nobody used for two months has a place of its own', () {
    Item phone(DateTime? used) => item('x', cls: ItemClass.state, lastUsed: used);
    expect(shelf(phone(ago(60)), Tier.t2), Shelf.forgotten);
    expect(shelf(phone(ago(59)), Tier.t2), Shelf.look);
    expect(shelf(phone(null), Tier.t2), Shelf.look, reason: 'not known is not unused');
    expect(shelf(phone(null), Tier.t1), Shelf.forgotten, reason: 'a rule says so');
  });

  test('temporary, but held: it can go later', () {
    JudgedItem held(Item i, {bool later = true}) =>
        JudgedItem(i, Verdict(Tier.notOffered, 'in use by java', later: later));
    expect(shelfOf(held(item('x')), now), Shelf.busy);
    expect(shelfOf(held(item('x'), later: false), now), Shelf.stays);
    expect(shelfOf(held(item('x', cls: ItemClass.state)), now), Shelf.stays);
    expect(shelfOf(held(item('x', actions: const [])), now), Shelf.stays);
  });

  test('easy and big together come first', () {
    double of(Item i, Tier t) => gain(judged(i, t), now);
    final cache = item('cache', size: 5, lastUsed: now);
    final active = item(
      'active',
      size: 7,
      cls: ItemClass.build,
      lastUsed: now,
      restore: const RestoreInfo('x', minutes: 5),
    );
    final bigActive = item('big', size: 60, cls: ItemClass.build, lastUsed: now);
    final phone = item(
      'phone',
      size: 30,
      cls: ItemClass.state,
      restore: const RestoreInfo('x', dataLost: true),
    );
    expect(of(cache, Tier.t0), greaterThan(of(active, Tier.t2)), reason: 'easier');
    expect(
      of(item('leftovers', size: 3.3), Tier.t0),
      lessThan(of(item('builds', size: 15.7, cls: ItemClass.build, lastUsed: now), Tier.t2)),
      reason: 'a little easier does not make up for five times the size',
    );
    expect(of(bigActive, Tier.t2), greaterThan(of(cache, Tier.t0)), reason: 'so much bigger');
    expect(of(active, Tier.t2), greaterThan(of(phone, Tier.t2)), reason: 'its data is lost');
    expect(of(item('none', actions: const []), Tier.notOffered), 0);
  });

  test('groups and the things in them are in that order', () {
    final groups = groupsOf(
      [
        judged(item('a', size: 1, category: 'Docker'), Tier.t0),
        judged(item('b', size: 2, category: 'Homebrew'), Tier.t0),
        judged(item('c', size: 3, category: 'Homebrew'), Tier.t0),
        judged(item('d', size: 90, cls: ItemClass.state, category: 'Homebrew'), Tier.t2),
      ],
      Shelf.temporary,
      now,
    );
    expect(groups.map((g) => g.category), ['Homebrew', 'Docker']);
    expect(groups.first.things.map((j) => j.item.title), ['c', 'b']);
  });
}
