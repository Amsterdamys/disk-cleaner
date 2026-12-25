import 'dart:async';

import 'package:disk_cleaner/app/app_model.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/plan/plan.dart';
import 'package:disk_cleaner/engine/scan/scanner.dart';
import 'package:disk_cleaner/engine/store/store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:disk_cleaner/engine/execute/executor.dart';
import 'package:disk_cleaner/engine/platform/platform_services.dart';
import 'package:disk_cleaner/engine/wire.dart';

import '../support/app.dart';
import '../support/temp.dart';
import '../support/items.dart';
import '../support/kb.dart';
import '../support/recognise.dart';

void main() {
  late Harness h;
  AppModel m() => h.model;
  setUp(() => h = Harness());

  PlanRow row(String title) => m().plan!.rows.singleWhere((r) => r.item.item.title == title);
  Tier tier(String title) =>
      m().analysis!.items.singleWhere((j) => j.item.title == title).verdict.tier;

  test('the target is 15% of the disk until chosen; the goal is what is missing', () async {
    await m().start();
    expect([m().target, m().goal], [80 * gb, 42 * gb]);
    m().saveSettings(m().settings.copyWith(targetBytes: 30 * gb));
    expect([m().target, m().goal], [30 * gb, 0]);
    expect(h.store.loadSettings().targetBytes, 30 * gb);
  });

  test('the start shows the last result and scans nothing', () async {
    final saved = SavedScan(tempDir().path);
    final first = Harness(saved: saved);
    await first.model.start();
    expect([first.scans, first.model.analysis], [0, null]);
    saved.save(exampleAnalysis());
    final next = Harness(saved: saved);
    await next.model.start();
    expect(next.scans, 0);
    expect(next.model.analysis!.items, hasLength(7));
    await next.model.scan();
    expect(next.expected, 5000, reason: 'the bar knows how much there was');
  });

  test('the old result stays while a scan runs, and after a cancelled or failed one', () async {
    await m().scan();
    final old = m().analysis;
    expect(old, isNotNull);

    h.scanGate = Completer();
    var running = m().scan();
    await pumpEventQueue();
    h.report(const ScanProgress(1200, '/h/code'));
    expect(m().scanning!.folders, 1200);
    expect(m().analysis, same(old));
    m().cancelScan();
    h.scanGate!.complete();
    await running;
    expect([m().scanning, m().analysis, m().problem], [null, same(old), null]);

    h.scanGate = null;
    h.failure = StateError('broken');
    await m().scan();
    expect(m().analysis, same(old));
    expect(m().problem, contains('broken'));
    h.failure = null;
    await m().scan();
    expect(m().problem, isNull);
  });

  test('a second scan or confirm while one runs does nothing', () async {
    h.scanGate = Completer();
    final running = m().scan();
    await pumpEventQueue();
    await m().scan();
    expect(h.scans, 1);
    h.scanGate!.complete();
    await running;

    m().prepare(m().goal);
    h.runGate = Completer();
    final run = m().confirm();
    await pumpEventQueue();
    expect(m().removing, isTrue);
    await m().confirm();
    await m().scan();
    expect(
      [h.runs, h.scans],
      [
        [false],
        1,
      ],
    );
    h.runGate!.complete();
    await run;
    expect(m().removing, isFalse);
  });

  test('after a run nothing is scanned: what went is taken out of the result', () async {
    final saved = SavedScan(tempDir().path);
    final h = Harness(saved: saved);
    final m = h.model;
    await m.scan();
    m.prepare(m.goal);
    final gone = [for (final r in m.plan!.selected) r.item.item.id];
    h.platform.facts = () => const VolumeFacts(total: 500 * gb, free: 80 * gb);
    await m.confirm();
    await pumpEventQueue();
    expect(h.scans, 1);
    expect([m.plan, m.report!.rows.length, m.scanning], [null, gone.length, null]);
    expect(m.analysis!.items.map((j) => j.item.id).toSet().intersection(gone.toSet()), isEmpty);
    expect(m.analysis!.items, hasLength(7 - gone.length));
    expect([m.volume!.free, m.analysis!.volume.free], [80 * gb, 80 * gb]);
    expect(saved.load()!.items, hasLength(7 - gone.length));
    m
      ..closeReport()
      ..go(Screen.overview);
    await pumpEventQueue();
    expect(h.scans, 1);
  });

  test('what was left alone or failed stays in the result', () async {
    await m().scan();
    m().prepare(m().goal);
    h.runResult = (plan, dry) => RunReport(
      freeBefore: 1,
      freeAfter: 1,
      dryRun: dry,
      rows: [
        for (final (i, r) in plan.selected.indexed)
          i.isEven ? RowResult(r, skipped: 'in use') : RowResult(r, error: 'no'),
      ],
    );
    await m().confirm();
    expect(m().analysis!.items, hasLength(7));
  });

  test('an old result is no reason to scan: each thing is checked again before it goes', () async {
    var time = now;
    final h = Harness(clock: () => time);
    await h.model.scan();
    time = now.add(const Duration(days: 2));
    h.model.prepare(h.model.goal);
    await h.model.confirm();
    expect(
      [h.scans, h.runs],
      [
        1,
        [false],
      ],
    );
  });

  test('a whole group goes into the plan and out again', () async {
    await m().scan();
    final phones = m().analysis!.items.where((j) => j.item.category.startsWith('Android')).toList();
    m().addAll(phones);
    expect(m().plan!.selected.map((r) => r.item.item.title), hasLength(2));
    m().addAll([m().analysis!.items.last]);
    expect(m().plan!.selected, hasLength(3));
    m().removeAll(phones);
    expect(m().plan!.selected, hasLength(1));
  });

  test('a dry run keeps the plan and scans nothing', () async {
    await m().scan();
    m().prepare(m().goal);
    await m().confirm(dryRun: true);
    await pumpEventQueue();
    expect(
      [h.runs, h.scans],
      [
        [true],
        1,
      ],
    );
    expect([m().plan, m().report!.dryRun], [isNotNull, true]);
  });

  test('a run stops a scan first', () async {
    await m().scan();
    m().prepare(m().goal);
    h.scanGate = Completer();
    final scan = m().scan();
    await pumpEventQueue();
    final run = m().confirm();
    await pumpEventQueue();
    expect(h.runs, isEmpty);
    expect(h.token.cancelled, isTrue);
    h.scanGate!.complete();
    h.scanGate = null;
    await (scan, run).wait;
    expect(h.runs, [false]);
  });

  test('nothing selected is nothing to run', () async {
    await m().scan();
    m().prepare(m().goal);
    m().toggleAll(m().plan!.rows, false);
    await m().confirm();
    expect(h.runs, isEmpty);
  });

  test('adding a thing to a plan, with the action chosen', () async {
    final both = item(
      'emulator',
      cls: ItemClass.state,
      actions: [
        const ItemAction(
          id: 'wipe',
          label: 'Wipe',
          method: Method.trash,
          paths: ['/h/e/data'],
          bytes: 5,
        ),
        const ItemAction(
          id: 'all',
          label: 'Delete',
          method: Method.trash,
          paths: ['/h/e'],
          bytes: 9,
        ),
      ],
    );
    h.result = exampleAnalysis([judged(both, Tier.t2), judged(item('cache'), Tier.t0)]);
    await m().scan();
    m().addToPlan(m().analysis!.items.first, both.actions.last);
    expect(m().plan!.selected.map((r) => r.action.id), ['all'], reason: 'only what was added');
    m().addToPlan(m().analysis!.items.first, both.actions.first);
    expect(m().plan!.selected.map((r) => r.action.id), ['wipe'], reason: 'one action at a time');
    expect(m().plannedAction(both)?.id, 'wipe');
    m().removeFromPlan(both);
    expect(m().plannedAction(both), isNull);
  });

  test('a new scan keeps the choices of the plan, and ticks nothing new', () async {
    await m().scan();
    m().prepare(m().goal);
    m().toggle(row('Docker cache'), false);
    m().toggle(row('Emulator: phone'), true);
    h.result = exampleAnalysis([...exampleItems(), judged(item('new cache', size: 5), Tier.t0)]);
    await m().scan();
    expect(
      m().plan!.selected.map((r) => r.item.item.title),
      unorderedEquals(['Package downloads', 'Idle project', 'Emulator: tablet', 'Emulator: phone']),
    );
    expect(m().plan!.goal, 42 * gb);
  });

  test('never touch: saved, and not offered at once', () async {
    h.disk.dir('/h/code/Docker cache');
    await m().scan();
    m().prepare(m().goal);
    expect(await m().neverTouch('~/code/Docker cache/'), isNull);
    expect(h.store.loadSettings().neverTouch, ['/h/code/Docker cache']);
    expect(tier('Docker cache'), Tier.notOffered);
    expect(m().plan!.rows.map((r) => r.item.item.title), isNot(contains('Docker cache')));
    expect(m().analysis!.totals[Tier.t0], (4.5 * gb).round());
    expect(m().analysis!.categories.singleWhere((c) => c.name == 'Docker').canGo, isEmpty);
  });

  test('never touch refuses what is no full path or is not there', () async {
    expect(await m().neverTouch('code'), contains('full path'));
    expect(await m().neverTouch('/h/../x'), contains('full path'));
    expect(await m().neverTouch('/'), contains('whole disk'));
    expect(await m().neverTouch('/h/none'), contains('nothing at'));
    expect(m().settings.neverTouch, isEmpty);
  });

  test('restoring marks the row, and says what went wrong', () async {
    HistoryEntry entry() => HistoryEntry(
      time: now,
      title: 'phone',
      reason: '',
      method: Method.trash,
      paths: const ['/h/e'],
      expected: 5,
      freed: 0,
      trashed: const {'/h/e': '/nowhere/e'},
    );
    h.store.addHistory(entry());
    h.model.reloadHistory();
    final why = await m().restore(m().history.single, '/h/e');
    expect(why, isNotNull, reason: 'there is no such file');
    expect(m().history.single.restored, isEmpty);
    expect(await m().restore(m().history.single, '/h/other'), contains('no longer'));
  });

  test('a store that cannot be opened is said once, and the app works', () async {
    final h2 = Harness(store: Store.open('/dev/null/x'));
    expect(h2.model.problem, contains('cannot be saved'));
    await h2.model.scan();
    expect(h2.model.analysis, isNotNull);
  });

  test('never touch keeps the real path, however it was typed', () async {
    h.disk
      ..dir('/private/tmp/keep')
      ..realPaths['/tmp/keep'] = '/private/tmp/keep';
    expect(await m().neverTouch('/tmp/keep'), isNull);
    expect(m().settings.neverTouch, ['/private/tmp/keep']);
  });

  test('that nothing can be saved stays said after a scan', () async {
    final h2 = Harness(store: Store.open('/dev/null/x'));
    await h2.model.scan();
    expect(h2.model.problem, contains('cannot be saved'));
  });
}
