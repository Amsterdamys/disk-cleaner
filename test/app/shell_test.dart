import 'package:disk_cleaner/app/plain.dart';
import 'package:disk_cleaner/engine/plan/shelf.dart';

import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:disk_cleaner/app/app_model.dart';
import 'package:disk_cleaner/app/theme.dart';
import 'package:disk_cleaner/app/widgets/scan_bar.dart';
import 'package:disk_cleaner/app/widgets/tier_mark.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/scan/scanner.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app.dart';
import '../support/recognise.dart';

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

  testWidgets('the hand shows over whatever can be pressed', (tester) async {
    final h = Harness(access: false);
    await h.model.scan();
    await pumpApp(tester, h);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    Future<void> over(Finder f, MouseCursor cursor) async {
      await mouse.moveTo(tester.getCenter(f));
      await tester.pump();
      expect(
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        cursor,
        reason: '$f',
      );
    }

    const hand = SystemMouseCursors.click;
    await over(find.text('Free 42.0 GB'), hand);
    await over(find.text('Scan again'), hand);
    await over(find.text('Folders'), hand);
    await over(find.text('Open System Settings'), hand);
    await over(find.byKey(const ValueKey('nav-plan')), hand);
    await over(find.byKey(const ValueKey('group-temporary-Docker')), hand);
    await over(find.text('Disk Cleaner'), SystemMouseCursors.basic);
    h.model.prepare(h.model.goal);
    await tester.pumpAndSettle();
    await over(find.byType(Switch).first, hand);
    await over(find.text('Dry run'), hand);
    h.model.go(Screen.overview);
    h.model.toggleOverview('group:temporary:Docker');
    await tester.pumpAndSettle();
    await over(find.byType(Checkbox).first, hand);
    h.model.openCategory('Docker');
    await tester.pumpAndSettle();
    await over(find.text('Back to Overview'), hand);
    await over(find.byTooltip('Show all categories'), hand);
    await over(
      find.textContaining('Evidence').evaluate().isEmpty
          ? find.textContaining('Files (')
          : find.textContaining('Evidence'),
      hand,
    );
  });

  testWidgets('the scan bar is on every screen: step, percent, files, time left', (tester) async {
    var time = now;
    final h = Harness(clock: () => time)..scanGate = Completer();
    await pumpApp(tester, h);
    final scan = h.model.scan();
    await tester.pump();
    expect(find.text('0%'), findsOneWidget);
    expect(find.textContaining('working out how long'), findsOneWidget);
    time = now.add(const Duration(seconds: 20));
    h.report(const ScanProgress(9, '', files: 1234567, bytes: 1, share: .4));
    await tester.pump();
    expect(find.text('40%'), findsOneWidget);
    expect(find.text('Reading the disk'), findsOneWidget);
    expect(find.text('1,234,567 files read · about 30 seconds left'), findsOneWidget);
    for (final s in Screen.values) {
      h.model.go(s);
      await tester.pump();
      expect(find.text('40%'), findsOneWidget, reason: s.name);
    }
    h.report(const ScanProgress(9, '', files: 1234567, share: .9, step: ScanStep.checking));
    await tester.pump();
    expect(find.text('Checking what can go'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    expect(h.token.cancelled, isTrue);
    h.scanGate!.complete();
    await scan;
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsNothing);
  });

  test('the time left is said in round words', () {
    String? left(int spent, double share) => timeLeft(Duration(seconds: spent), share);
    expect(left(2, .5), isNull);
    expect(left(60, .01), isNull);
    expect(left(10, .5), 'about 10 seconds left');
    expect(left(50, .9), 'a few seconds left');
    expect(left(60, .4), 'about a minute and a half left');
    expect(left(60, .2), 'about 4 minutes left');
  });

  testWidgets('every tier mark shows its word', (tester) async {
    for (final (tier, word) in [
      (Tier.t0, 'Safe to remove'), (Tier.t1, 'Probably safe'), (Tier.t2, 'Check first'), //
      (Tier.notOffered, 'Leave alone'),
    ]) {
      await tester.pumpWidget(MaterialApp(theme: appTheme(), home: TierMark(tier)));
      expect(find.text(word), findsOneWidget);
    }
  });

  testWidgets('every shelf mark shows its name', (tester) async {
    for (final shelf in Shelf.values) {
      await tester.pumpWidget(MaterialApp(theme: appTheme(), home: ShelfMark(shelf)));
      expect(find.text(shelfWord(shelf)), findsOneWidget);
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
