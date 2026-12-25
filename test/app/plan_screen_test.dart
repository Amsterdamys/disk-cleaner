import 'dart:async';

import 'package:disk_cleaner/app/app_model.dart';
import 'package:disk_cleaner/engine/execute/executor.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/verdict/judge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app.dart';
import '../support/items.dart';
import '../support/kb.dart';

void main() {
  Future<Harness> planned(WidgetTester tester, {int? goal, List<JudgedItem>? items}) async {
    final h = Harness(items: items);
    await h.model.scan();
    h.model.prepare(goal ?? h.model.goal);
    await pumpApp(tester, h);
    return h;
  }

  Finder rowSwitch(String title) =>
      find.descendant(of: find.byKey(ValueKey('row-$title')), matching: find.byType(Switch));

  testWidgets('T2 rows start off; totals and button follow the switches', (tester) async {
    await planned(tester);
    expect(find.text('Plan: free 42.0 GB'), findsOneWidget);
    expect(
      find.text(
        '39.1 GB selected · 24.5 GB at once, 14.6 GB when the Trash is emptied · '
        'from the scan just now',
      ),
      findsOneWidget,
    );
    expect(find.text('Remove 39.1 GB'), findsOneWidget);
    expect(tester.widget<Switch>(rowSwitch('Emulator: phone')).value, isFalse);
    await tester.ensureVisible(rowSwitch('Emulator: phone'));
    await tester.tap(rowSwitch('Emulator: phone'));
    await tester.pump();
    expect(find.text('Remove 50.1 GB'), findsOneWidget);
  });

  testWidgets('every row says what happens to it', (tester) async {
    await planned(tester);
    for (final (title, word) in [('Docker cache', 'deleted'), ('Emulator: tablet', 'to Trash')]) {
      final row = find.byKey(ValueKey('row-$title'));
      expect(
        find.descendant(of: row, matching: find.text(word)),
        findsOneWidget,
        reason: title,
      );
    }
  });

  testWidgets('more than three of a category fold into one row with one switch', (tester) async {
    final h = await planned(
      tester,
      goal: 0,
      items: [
        for (var i = 0; i < 4; i++) judged(item('cache $i'), Tier.t0),
        for (var i = 0; i < 3; i++)
          judged(item('tmp $i', category: 'Temp and crash files'), Tier.t0),
      ],
    );
    final group = find.byKey(const ValueKey('group-t0-Package manager caches'));
    expect(
      find.descendant(of: group, matching: find.text('Downloaded packages: 4 things')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('row-cache 0')), findsNothing);
    expect(find.byKey(const ValueKey('row-tmp 0')), findsOneWidget);

    await tester.tap(find.descendant(of: group, matching: find.byType(Switch)));
    await tester.pump();
    expect(h.model.plan!.selected, hasLength(3));
    await tester.tap(find.descendant(of: group, matching: find.byType(Switch)));
    await tester.pump();
    expect(h.model.plan!.selected, hasLength(7));

    await tester.tap(find.text('Downloaded packages: 4 things'));
    await tester.pump();
    await tester.tap(rowSwitch('cache 0'));
    await tester.pump();
    expect(h.model.plan!.selected, hasLength(6));
    expect(find.descendant(of: group, matching: find.text('3 of 4 selected')), findsOneWidget);
  });

  testWidgets('short of the goal is said with what to do', (tester) async {
    await planned(tester);
    expect(find.textContaining('Short by 2.9 GB'), findsOneWidget);
    expect(
      tester.getTopLeft(find.textContaining('Short by')).dy,
      lessThan(tester.getTopLeft(find.text('Remove 39.1 GB')).dy),
      reason: 'seen before the button, not under a long list',
    );
    expect(find.textContaining('Check first'), findsWidgets);
  });

  testWidgets('a second confirmation lists what cannot be undone', (tester) async {
    final h = await planned(
      tester,
      items: [
        judged(
          item(
            'Trash',
            size: 5,
            cls: ItemClass.personal,
            method: Method.emptyTrash,
            category: 'Trash',
          ),
          Tier.t1,
        ),
        judged(item('cache'), Tier.t0),
      ],
    );
    await tester.tap(find.text('Remove 6.0 GB'));
    await tester.pumpAndSettle();
    expect(h.runs, isEmpty);
    final dialog = find.byType(AlertDialog);
    expect(find.descendant(of: dialog, matching: find.text('Trash')), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('cache')), findsNothing);
    await tester.tap(find.text('Back to the plan'));
    await tester.pumpAndSettle();
    expect(h.runs, isEmpty);
    await tester.tap(find.text('Remove 6.0 GB'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove for good'));
    await tester.pumpAndSettle();
    expect(h.runs, [false]);
  });

  testWidgets('a yes counts only for the plan it was asked about', (tester) async {
    final trash = judged(
      item('Trash', size: 5, cls: ItemClass.personal, method: Method.emptyTrash, category: 'Trash'),
      Tier.t1,
    );
    final h = await planned(tester, items: [trash]);
    await tester.tap(find.text('Remove 5.0 GB'));
    await tester.pumpAndSettle();
    await h.model.scan();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove for good'));
    await tester.pumpAndSettle();
    expect(h.runs, isEmpty);
    expect(find.textContaining('A new scan changed the plan'), findsOneWidget);
  });

  testWidgets('things emptied at the end are not said to be in the Trash', (tester) async {
    final h = await planned(
      tester,
      items: [judged(item('phone', cls: ItemClass.build, method: Method.trash), Tier.t0)],
    );
    h.model.setEmptyAtEnd(true);
    await tester.pump();
    await tester.tap(find.text('Remove 1.0 GB'));
    await tester.pumpAndSettle();
    expect(find.textContaining('restore it from History'), findsNothing);
    expect(find.text('Deleted'), findsOneWidget);
  });

  testWidgets('no second confirmation for safe and Trash rows', (tester) async {
    final h = await planned(tester);
    await tester.tap(find.text('Remove 39.1 GB'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(h.runs, [false]);
  });

  testWidgets('emptying at the end is off, and asks for the rows it makes final', (tester) async {
    final h = await planned(tester);
    final empty = find.byKey(const ValueKey('empty-at-end'));
    expect(tester.widget<Switch>(empty).value, isFalse);
    await tester.ensureVisible(empty);
    await tester.tap(empty);
    await tester.pump();
    expect(h.model.plan!.emptyAtEnd, isTrue);
    expect(
      find.text('39.1 GB selected · free as soon as it finishes · from the scan just now'),
      findsOneWidget,
    );
    await tester.tap(find.text('Remove 39.1 GB'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('Emulator: tablet')),
      findsOneWidget,
    );
  });

  testWidgets('nothing selected: the buttons are off', (tester) async {
    final h = await planned(tester);
    h.model.toggleAll(h.model.plan!.rows, false);
    await tester.pump();
    await tester.tap(find.text('Nothing selected'));
    await tester.tap(find.text('Dry run'), warnIfMissed: false);
    await tester.pump();
    expect(h.runs, isEmpty);
  });

  testWidgets('Enter and Space never remove anything by themselves', (tester) async {
    final h = await planned(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(h.runs, isEmpty);
  });

  testWidgets('dry run shows "would free" and changes nothing', (tester) async {
    final h = await planned(tester);
    await tester.tap(find.text('Dry run'));
    await tester.pumpAndSettle();
    expect(h.runs, [true]);
    expect(find.text('Dry run: would free 39.1 GB'), findsOneWidget);
    expect(find.textContaining('Nothing was removed'), findsOneWidget);
    await tester.tap(find.text('Back to the plan'));
    await tester.pumpAndSettle();
    expect(find.text('Remove 39.1 GB'), findsOneWidget);
  });

  testWidgets('while removing: current row, progress, no second start', (tester) async {
    final h = await planned(tester);
    h.runGate = Completer();
    await tester.tap(find.text('Remove 39.1 GB'));
    await tester.pump();
    h.progress(1, 4, 'Emulator: tablet');
    await tester.pump();
    expect(find.text('Emulator: tablet'), findsOneWidget);
    expect(find.text('2 of 4'), findsOneWidget);
    expect(find.textContaining('Remove 39'), findsNothing);
    h.runGate!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('result: freed, skipped with reasons, the gap, history problem', (tester) async {
    final h = await planned(tester);
    h.runResult = (plan, dry) {
      final rows = plan.selected.toList();
      return RunReport(
        freeBefore: 38 * gb,
        freeAfter: 41 * gb,
        dryRun: false,
        rows: [
          RowResult(rows[0], freed: 3 * gb),
          RowResult(rows[1], skipped: 'in use by node'),
          RowResult(rows[2], error: 'could not remove x'),
          RowResult(rows[3]),
        ],
        gap: 'Some files shared their data.',
        historyProblem: 'History could not be saved: the disk is full.',
      );
    };
    await tester.tap(find.text('Remove 39.1 GB'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('restore it from History'),
      findsNothing,
      reason: 'it is not in there',
    );
    for (final text in [
      '3.0 GB freed',
      '38.0 GB free before, 41.0 GB now',
      'Left alone: in use by node',
      'could not remove x',
      'Some files shared their data.',
      'History could not be saved: the disk is full.',
    ]) {
      expect(find.textContaining(text), findsOneWidget, reason: text);
    }
    await tester.tap(find.text('Done'));
    await tester.pump();
    expect(h.model.screen, Screen.overview);
    expect(h.model.report, isNull);
  });

  testWidgets('with no plan it offers to prepare one', (tester) async {
    final h = Harness();
    await h.model.scan();
    h.model.go(Screen.plan);
    await pumpApp(tester, h);
    await tester.tap(find.text('Free 42.0 GB'));
    await tester.pump();
    expect(h.model.plan, isNotNull);
  });

  for (final (size, scale) in fits) {
    testWidgets('fits $size at text size $scale', (tester) async {
      final h = Harness(
        items: [
          ...exampleItems(),
          for (var i = 0; i < 9; i++)
            judged(
              item('Claude Code scratch folder: 0123456789-$i', category: 'AI coding tools'),
              Tier.t0,
            ),
        ],
      );
      await h.model.scan();
      h.model.prepare(h.model.goal);
      await pumpApp(tester, h, size: size, textScale: scale);
      h.runGate = Completer();
      final run = h.model.confirm();
      await tester.pump();
      h.progress(1, 4, 'Emulator: tablet');
      await tester.pump();
      h.runGate!.complete();
      await run;
      await tester.pumpAndSettle();
    });
  }
}
