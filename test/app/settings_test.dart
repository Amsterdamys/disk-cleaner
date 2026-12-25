import 'package:disk_cleaner/app/app_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app.dart';
import '../support/kb.dart';

void main() {
  Future<Harness> open(WidgetTester tester) async {
    final h = Harness();
    await h.model.scan();
    h.model.go(Screen.settings);
    await pumpApp(tester, h);
    return h;
  }

  testWidgets('the target moves in steps of 10 GB, below the disk size', (tester) async {
    final h = await open(tester);
    expect(find.text('80 GB'), findsOneWidget);
    await tester.tap(find.byTooltip('More free space'));
    await tester.pump();
    expect([h.model.target, h.store.loadSettings().targetBytes], [90 * gb, 90 * gb]);
    await tester.tap(find.byTooltip('Less free space'));
    await tester.tap(find.byTooltip('Less free space'));
    await tester.pump();
    expect(h.model.target, 70 * gb);

    h.model.saveSettings(h.model.settings.copyWith(targetBytes: 490 * gb));
    await tester.pump();
    await tester.tap(find.byTooltip('More free space'));
    expect(h.model.target, 490 * gb);
    h.model.saveSettings(h.model.settings.copyWith(targetBytes: 10 * gb));
    await tester.pump();
    await tester.tap(find.byTooltip('Less free space'));
    expect(h.model.target, 10 * gb);
  });

  testWidgets('idle days and the size of unknown things; they need a new scan', (tester) async {
    final h = await open(tester);
    expect(find.text('Scan again to use the new settings'), findsNothing);
    await tester.tap(find.text('180 days'));
    await tester.pump();
    await tester.tap(find.text('1 GB'));
    await tester.pump();
    final s = h.store.loadSettings();
    expect([s.staleDays, s.candidateBytes], [180, 1 * gb]);
    expect(find.text('Scan again to use the new settings'), findsOneWidget);
    await tester.tap(find.text('Scan again'));
    await tester.pumpAndSettle();
    expect(h.scans, 2);
    expect(find.text('Scan again to use the new settings'), findsNothing);
  });

  testWidgets('never-touch list: add by typing, refuse with a reason, remove', (tester) async {
    final h = await open(tester);
    h.disk.dir('/h/code/precious');
    await tester.enterText(find.byType(TextField), 'code');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.textContaining('full path'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '/h/none');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('There is nothing at /h/none.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '~/code/precious');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('~/code/precious'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(find.textContaining('nothing at'), findsNothing);
    await tester.tap(find.byTooltip('Take off the list'));
    await tester.pump();
    expect(h.store.loadSettings().neverTouch, isEmpty);
  });

  testWidgets('or by choosing a folder', (tester) async {
    final h = await open(tester);
    h.disk.dir('/h/code/precious');
    h.platform.chosen = '/h/code/precious';
    await tester.tap(find.text('Choose a folder'));
    await tester.pumpAndSettle();
    expect(h.model.settings.neverTouch, ['/h/code/precious']);
  });

  for (final (size, scale) in fits) {
    testWidgets('fits $size at text size $scale', (tester) async {
      final h = await open(tester);
      h.model.saveSettings(
        h.model.settings.copyWith(
          staleDays: 30,
          neverTouch: [for (var i = 0; i < 9; i++) '/h/a/long/folder/name/$i'],
        ),
      );
      await pumpApp(tester, h, size: size, textScale: scale);
    });
  }
}
