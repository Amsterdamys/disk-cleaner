import 'package:disk_cleaner/app/app_model.dart';
import 'package:disk_cleaner/app/theme.dart';
import 'package:disk_cleaner/app/widgets/tier_mark.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app.dart';

void main() {
  const names = ['Overview', 'What can go', 'Plan', 'History', 'Settings'];

  testWidgets('the sidebar changes screens by click', (tester) async {
    final h = Harness();
    await pumpApp(tester, h);
    for (final (i, name) in names.indexed) {
      await tester.tap(find.byKey(ValueKey('nav-${Screen.values[i].name}')));
      await tester.pump();
      expect(h.model.screen, Screen.values[i], reason: name);
    }
  });

  testWidgets('and by command and a number', (tester) async {
    final h = Harness();
    await pumpApp(tester, h);
    const keys = [
      LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, //
      LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5,
    ];
    for (var i = 4; i >= 0; i--) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(keys[i]);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(h.model.screen, Screen.values[i]);
    }
  });

  testWidgets('a problem is shown and can be dismissed', (tester) async {
    final h = Harness()..failure = StateError('broken');
    await h.model.scan();
    await pumpApp(tester, h);
    expect(find.textContaining('broken'), findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pump();
    expect(find.textContaining('broken'), findsNothing);
  });

  testWidgets('every tier mark shows its word', (tester) async {
    for (final (tier, word) in [
      (Tier.t0, 'Safe'), (Tier.t1, 'Likely fine'), (Tier.t2, 'Your call'), //
      (Tier.notOffered, 'Not offered'),
    ]) {
      await tester.pumpWidget(MaterialApp(theme: appTheme(), home: TierMark(tier)));
      expect(find.text(word), findsOneWidget);
    }
  });

  test('text colours are readable on the window and its cards', () {
    double contrast(Color a, Color b) {
      final (x, y) = (a.computeLuminance() + .05, b.computeLuminance() + .05);
      return x > y ? x / y : y / x;
    }

    for (final ground in [windowColors.last, Color.alphaBlend(panelColor, windowColors.last)]) {
      for (final c in [textColor, mutedColor, failColor, accentTextColor]) {
        expect(contrast(c, ground), greaterThanOrEqualTo(4.5), reason: '$c on $ground');
      }
      // A mark beside its word, not text.
      for (final t in Tier.values) {
        expect(contrast(tierColor(t), ground), greaterThanOrEqualTo(3), reason: '$t on $ground');
      }
    }
  });
}
