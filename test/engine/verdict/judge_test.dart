import 'package:disk_cleaner/engine/evidence/open_files.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/kb/rule.dart';
import 'package:disk_cleaner/engine/platform/process_runner.dart';
import 'package:disk_cleaner/engine/verdict/judge.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/items.dart';
import '../../support/recognise.dart';

const day = TierRule(Tier.notOffered, {Tier.t0: TierWhen(unchangedHours: 24, ownedByUser: true)});
const state90 = TierRule(Tier.t2, {Tier.t1: TierWhen(unusedDays: 90)});

void main() {
  void row(String name, Item i, Tier tier, String reason, {Future<OpenFiles> Function()? open}) {
    test(name, () async {
      final v = judge(i, testGuard(), await (open ?? openFiles)(), now);
      expect(v.reason, contains(reason));
      expect(v.tier, tier);
    });
  }

  row('protected path', item('x', paths: ['/h/.ssh']), Tier.notOffered, 'protected');
  row(
    'open file',
    item('x'),
    Tier.notOffered,
    'in use by postgres',
    open: () => openFiles(lsof: 'p1\ncpostgres\nn/h/code/x/db\n'),
  );
  row('lock file', item('x', lockFile: 'a.lock'), Tier.notOffered, 'running');
  row(
    'running process',
    item(
      'x',
      held: const HeldBy(processName: 'qemu-*', argsContain: 'phone'),
    ),
    Tier.notOffered,
    'running',
    open: () => openFiles(comm: '5 /bin/qemu-arm\n', args: '5 qemu-arm -avd phone\n'),
  );
  row('explain only', item('x', actions: []), Tier.notOffered, 'explained only');
  row('a safe rule', item('x'), Tier.t0, 'by itself');
  row('safe, but its app runs', item('x', ownerRunning: 'Example'), Tier.t2, 'quit Example first');
  row(
    'changed an hour ago',
    item('x', tier: day, lastUsed: now.subtract(const Duration(hours: 1))),
    Tier.notOffered,
    'changed in the last 24 hours',
  );
  row('quiet for two days', item('x', tier: day, lastUsed: daysAgo(2)), Tier.t0, '');
  row(
    'of another user',
    item('x', tier: day, lastUsed: daysAgo(2), ownedByUser: false),
    Tier.notOffered,
    'another user',
  );
  row(
    'state unused 91 days',
    item('x', cls: ItemClass.state, tier: state90, lastUsed: daysAgo(91)),
    Tier.t1,
    'not used for 91 days',
  );
  row(
    'state unused 89 days',
    item('x', cls: ItemClass.state, tier: state90, lastUsed: daysAgo(89)),
    Tier.t2,
    'last used 89 days ago',
  );
  row(
    'state, last use unknown',
    item('x', cls: ItemClass.state, tier: state90),
    Tier.t2,
    'not known when',
  );
  row(
    'candidate',
    item(
      'x',
      cls: ItemClass.unknown,
      candidate: true,
      category: 'Unrecognised',
      tier: const TierRule(Tier.t2),
    ),
    Tier.t2,
    'not recognised',
  );
  row('class limit: state is never safe', item('x', cls: ItemClass.state), Tier.t1, '');
  row('class limit: personal is never safe', item('x', cls: ItemClass.personal), Tier.t1, '');

  test('when open files are not known, nothing is safe or likely fine', () async {
    final none = await OpenFiles.snapshot(FakeProcessRunner());
    for (final i in [
      item('x'),
      item('y', cls: ItemClass.state, tier: state90, lastUsed: daysAgo(200)),
    ]) {
      final v = judge(i, testGuard(), none, now);
      expect(v.tier, Tier.t2);
      expect(v.reason, 'could not check whether it is in use');
    }
  });

  test('something held inside a part that would stay does not hold the rest', () async {
    final i = item(
      'x',
      actions: const [
        ItemAction(
          id: 'a',
          label: 'Remove',
          method: Method.delete,
          paths: ['/h/code/x/old'],
          bytes: 5,
        ),
      ],
    );
    final o = await openFiles(lsof: 'p1\ncnode\nn/h/code/x/new/f\n');
    expect(judge(i, testGuard(), o, now).tier, Tier.t0);
  });

  test('what only has to be closed, or to rest, can go later', () async {
    Future<bool> later(Item i, [String lsof = 'p1\ncother\nn/x\n']) async =>
        judge(i, testGuard(), await openFiles(lsof: lsof), now).later;
    expect(await later(item('x'), 'p1\ncjava\nn/h/code/x/db\n'), isTrue);
    expect(await later(item('x', lockFile: 'a.lock')), isTrue);
    expect(await later(item('x', tier: day, lastUsed: now)), isTrue);
    expect(await later(item('x')), isFalse, reason: 'it can go now');
    expect(await later(item('x', actions: [])), isFalse);
    expect(await later(item('x', paths: ['/h/.ssh'])), isFalse);
    expect(await later(item('x', tier: const TierRule(Tier.notOffered))), isFalse);
  });
}
