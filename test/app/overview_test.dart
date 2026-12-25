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

    await tester.tap(find.byKey(const ValueKey('group-t0-Docker')));
    expect(
      [h.model.screen, h.model.tierFilter, h.model.categoryFilter],
      [Screen.whatCanGo, Tier.t0, 'Docker'],
    );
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
