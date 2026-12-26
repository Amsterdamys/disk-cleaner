import 'package:disk_cleaner/app/app_model.dart';
import 'package:disk_cleaner/engine/analysis.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/verdict/judge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app.dart';
import '../support/items.dart';
import '../support/kb.dart';

void main() {
  Future<Harness> scanned(
    WidgetTester tester, {
    bool access = true,
    List<JudgedItem>? items,
  }) async {
    final h = Harness(access: access, items: items);
    await h.model.scan();
    await pumpApp(tester, h);
    return h;
  }

  testWidgets('says what is free, calmly', (tester) async {
    await scanned(tester);
    expect(find.text('38.0 GB free of 500.0 GB'), findsOneWidget);
    expect(find.textContaining('Your target is 80.0 GB'), findsOneWidget);
    for (final word in ['full', 'risk', 'warning', '!']) {
      expect(find.textContaining(word), findsNothing);
    }
  });

  testWidgets('the ring is also words', (tester) async {
    final semantics = tester.ensureSemantics();
    await scanned(tester);
    expect(
      find.bySemanticsLabel(
        '462.0 GB used of 500.0 GB. '
        '24.5 GB safe to remove, 14.6 GB probably safe, 19.0 GB check first.',
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('categories, each with what can go', (tester) async {
    await scanned(tester);
    await tester.tap(find.text('Biggest'));
    await tester.pump();
    final android = find.byKey(const ValueKey('category-Android emulators and SDK'));
    for (final text in [
      'Simulated Android phones',
      '25.6 GB',
      '14.6 GB probably safe',
      '11.0 GB check first',
    ]) {
      expect(
        find.descendant(of: android, matching: find.text(text)),
        findsOneWidget,
        reason: text,
      );
    }
  });

  testWidgets('at most ten of them', (tester) async {
    await scanned(
      tester,
      items: [
        for (final (i, c) in categories.indexed)
          judged(item('x$i', size: 20.0 - i, category: c), Tier.t0),
      ],
    );
    await tester.tap(find.text('Biggest'));
    await tester.pump();
    final cards = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('category-'),
      skipOffstage: false,
    );
    expect(cards, findsNWidgets(10));
  });

  testWidgets('a category opens the list with only its things', (tester) async {
    final h = await scanned(tester);
    await tester.tap(find.text('Biggest'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('category-Docker')));
    expect([h.model.screen, h.model.categoryFilter], [Screen.whatCanGo, 'Docker']);
  });

  testWidgets('Free prepares the plan and opens it', (tester) async {
    final h = await scanned(tester);
    await tester.tap(find.text('Free 42.0 GB'));
    expect([h.model.screen, h.model.plan!.goal], [Screen.plan, 42 * gb]);
    expect(h.runs, isEmpty);
  });

  testWidgets('at the target the button is Free everything safe', (tester) async {
    final h = await scanned(tester);
    h.model.saveSettings(h.model.settings.copyWith(targetBytes: 30 * gb));
    await tester.pump();
    await tester.tap(find.text('Free everything safe'));
    expect(h.model.plan!.selected.map((r) => r.item.verdict.tier).toSet(), {Tier.t0});
  });

  testWidgets('nothing left to remove is said, with no button to press', (tester) async {
    final h = await scanned(tester, items: [exampleItems().last]);
    expect(find.text('Nothing to free was found'), findsOneWidget);
    expect(find.textContaining('Free 42'), findsNothing);
    expect(h.model.plan, isNull);
  });

  testWidgets('everything stands under whether it can go, in plain words', (tester) async {
    final h = await scanned(tester);
    for (final text in ['Safe to remove', 'Probably safe', 'Check first', 'Leave alone']) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    String total(Tier t) => tester.widget<Text>(find.byKey(ValueKey('total-${t.name}'))).data!;
    expect(Tier.values.map(total), ['24.5 GB', '14.6 GB', '19.0 GB', '24.0 GB']);
    final packages = find.byKey(const ValueKey('group-t0-Project dependencies and build output'));
    expect(
      find.descendant(of: packages, matching: find.text('Project files that can be made again')),
      findsOneWidget,
    );
    expect(find.text('Simulated iPhones'), findsNothing, reason: 'what stays is closed at first');
    await tester.ensureVisible(find.text('Show'));
    await tester.tap(find.text('Show'));
    await tester.pump();
    expect(find.text('Simulated iPhones', skipOffstage: false), findsOneWidget);

    expect(h.model.screen, Screen.overview);
  });

  /// One category with ten things.
  final many = [
    for (var i = 0; i < 10; i++)
      judged(item('phone $i', size: 20.0 - i, category: 'Android emulators and SDK'), Tier.t2),
  ];
  final phones = find.byKey(const ValueKey('group-t2-Android emulators and SDK'));

  testWidgets('a category opens in place and closes again', (tester) async {
    final h = await scanned(tester, items: many);
    expect(find.text('phone 0'), findsNothing);
    await tester.tap(phones);
    await tester.pump();
    expect(h.model.screen, Screen.overview);
    expect(find.text('phone 0'), findsOneWidget);
    expect(find.text('phone 9'), findsNothing, reason: 'the biggest ones only');
    expect(find.textContaining('Real phones are not touched'), findsOneWidget);
    await tester.tap(phones);
    await tester.pump();
    expect(find.text('phone 0'), findsNothing);
  });

  testWidgets('things are put in the plan without leaving', (tester) async {
    final h = await scanned(tester, items: many);
    await tester.tap(phones);
    await tester.pump();
    final box = find.byKey(const ValueKey('pick-test:phone 0'));
    await tester.tap(box);
    await tester.pump();
    expect(h.model.plan!.selected.map((r) => r.item.item.title), ['phone 0']);
    await tester.tap(box);
    await tester.pump();
    expect(h.model.plan!.selected, isEmpty);

    final all = find.text('Add all 10 to the plan · 155.0 GB');
    await tester.ensureVisible(all);
    await tester.tap(all);
    await tester.pump();
    expect(h.model.plan!.selected, hasLength(10));
    expect([h.model.screen, h.runs.length], [Screen.overview, 0]);
  });

  testWidgets('from the details one button leads back to the same place', (tester) async {
    final h = await scanned(tester, items: many);
    await tester.tap(phones);
    await tester.pump();
    await tester.tap(find.text('phone 1'));
    await tester.pumpAndSettle();
    expect(
      [h.model.screen, h.model.selectedId, h.model.categoryFilter],
      [Screen.whatCanGo, 'test:phone 1', 'Android emulators and SDK'],
    );
    await tester.tap(find.text('Back to Overview'));
    await tester.pumpAndSettle();
    expect(h.model.screen, Screen.overview);
    expect(find.text('phone 1'), findsOneWidget, reason: 'still open');

    await tester.tap(find.byKey(const ValueKey('nav-whatCanGo')));
    await tester.pumpAndSettle();
    expect(find.text('Back to Overview'), findsNothing, reason: 'came from the sidebar');
  });

  testWidgets('Biggest and its place are kept too', (tester) async {
    await scanned(tester);
    await tester.tap(find.text('Biggest'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('category-Docker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back to Overview'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('category-Docker')), findsOneWidget);
  });

  final uneven = [
    judged(item('packages', size: 16), Tier.t0),
    judged(item('app cache', size: .23, category: 'App caches and logs'), Tier.t0),
    judged(item('build', size: .0045, category: 'Docker'), Tier.t0),
    judged(item('copy', size: .0089, category: 'Git worktrees'), Tier.t1),
    judged(item('phone', size: 94, category: 'Android emulators and SDK'), Tier.t2),
  ];

  testWidgets('big groups come first; a tiny one is a closed line below them', (tester) async {
    await scanned(tester, items: uneven);
    double top(Tier t) => tester.getTopLeft(find.byKey(ValueKey('total-${t.name}'))).dy;
    expect(top(Tier.t0), lessThan(top(Tier.t2)), reason: 'both are big: the safe one is first');
    expect(top(Tier.t2), lessThan(top(Tier.t1)));
    final copy = find.byKey(const ValueKey('group-t1-Git worktrees'), skipOffstage: false);
    expect(copy, findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('show-t1')));
    await tester.tap(find.byKey(const ValueKey('show-t1')));
    await tester.pump();
    expect(copy, findsOneWidget);
  });

  testWidgets('tiny categories are one line that opens', (tester) async {
    await scanned(tester, items: uneven);
    final tiny = find.byKey(const ValueKey('group-t0-Docker'));
    expect(find.byKey(const ValueKey('group-t0-Package manager caches')), findsOneWidget);
    expect(tiny, findsNothing);
    final line = find.byKey(const ValueKey('smaller-t0'));
    expect(find.descendant(of: line, matching: find.text('234.5 MB')), findsOneWidget);
    await tester.tap(line);
    await tester.pump();
    expect(tiny, findsOneWidget);
  });

  testWidgets('when everything is small, nothing is hidden for it', (tester) async {
    await scanned(tester, items: uneven.sublist(1, 4));
    expect(find.byKey(const ValueKey('group-t0-Docker')), findsOneWidget);
    expect(find.byKey(const ValueKey('group-t1-Git worktrees')), findsOneWidget);
  });

  testWidgets('a tier with nothing in it says so', (tester) async {
    await scanned(tester, items: [exampleItems()[4]]);
    expect(find.text('Nothing right now.', skipOffstage: false), findsNWidgets(3));
  });

  testWidgets('no Full Disk Access: a row says so and opens Settings', (tester) async {
    final h = await scanned(tester, access: false);
    expect(find.textContaining('Full Disk Access'), findsOneWidget);
    await tester.tap(find.text('Open System Settings'));
    expect(h.platform.settingsOpened, 1);
  });

  testWidgets('tree opens a folder; an item in it opens its card', (tester) async {
    final h = Harness();
    h.result = Analysis.of(
      finished: h.result.finished,
      volume: h.result.volume,
      items: h.result.items,
      tree: const [
        TreeRow('/h', '/h', 90 * gb, [
          TreeRow('/h/code', 'code', 40 * gb, [
            TreeRow(
              '/h/code/Docker cache',
              'Docker cache',
              20 * gb,
              [],
              itemId: 'test:Docker cache',
              tier: Tier.t0,
            ),
          ]),
        ]),
      ],
      unreadBytes: 60 * gb,
      unreadable: const [],
    );
    await h.model.scan();
    await pumpApp(tester, h);
    await tester.tap(find.text('Folders'));
    await tester.pump();
    expect(find.text('Your home folder'), findsOneWidget);
    expect(find.text('macOS, and folders this app cannot read'), findsOneWidget);
    expect(find.text('Docker cache'), findsNothing);
    await tester.tap(find.text('code'));
    await tester.pump();
    await tester.tap(find.text('Docker cache'));
    expect([h.model.screen, h.model.selectedId], [Screen.whatCanGo, 'test:Docker cache']);
  });

  testWidgets('first start without results offers a scan', (tester) async {
    final h = Harness();
    await h.model.start();
    await pumpApp(tester, h);
    expect(find.text('38.0 GB free of 500.0 GB'), findsOneWidget);
    expect(find.textContaining('removes nothing'), findsOneWidget);
    await tester.tap(find.text('Scan this Mac'));
    await tester.pumpAndSettle();
    expect(h.scans, 1);
  });

  testWidgets('the main button is in view in the smallest window', (tester) async {
    final h = Harness(access: false);
    await h.model.scan();
    await pumpApp(tester, h, size: const Size(1100, 720));
    await tester.tap(find.text('Free 42.0 GB'));
    expect(h.model.screen, Screen.plan);
    await tester.pump();
    h.model.go(Screen.overview);
    await tester.pump();
    expect(tester.getBottomLeft(find.text('Free 42.0 GB')).dy, lessThan(660));
  });

  for (final (size, scale) in fits) {
    testWidgets('fits $size at text size $scale', (tester) async {
      final h = Harness(access: false);
      await h.model.start();
      await pumpApp(tester, h, size: size, textScale: scale);
      await h.model.scan();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Folders'));
      await tester.pumpAndSettle();
    });
  }
}
