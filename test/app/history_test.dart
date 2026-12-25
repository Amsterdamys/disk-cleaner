import 'package:disk_cleaner/app/app_model.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/store/store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app.dart';
import '../support/kb.dart';
import '../support/recognise.dart';

HistoryEntry entry(
  String title, {
  Map<String, String> trashed = const {},
  Method method = Method.trash,
  String? error,
  int freed = 0,
  Set<String> restored = const {},
}) => HistoryEntry(
  time: daysAgo(3),
  title: title,
  reason: 'not used for 120 days',
  method: method,
  paths: trashed.isEmpty ? ['/h/$title'] : trashed.keys.toList(),
  expected: 4 * gb,
  freed: freed,
  trashed: trashed,
  error: error,
  restored: restored,
  restore: 'Create the device again.',
);

void main() {
  Future<Harness> open(WidgetTester tester, List<HistoryEntry> entries) async {
    final h = Harness();
    for (final e in entries) {
      h.store.addHistory(e);
    }
    h.model
      ..reloadHistory()
      ..go(Screen.history);
    await pumpApp(tester, h);
    return h;
  }

  testWidgets('says when there is nothing', (tester) async {
    await open(tester, []);
    expect(find.text('Nothing has been removed yet'), findsOneWidget);
  });

  testWidgets('lists what, when, how much, why and how', (tester) async {
    await open(tester, [entry('npm cache', method: Method.delete, freed: 4 * gb)]);
    for (final text in ['npm cache', '3 days ago', '4.0 GB', 'not used for 120 days', 'Deleted']) {
      expect(find.textContaining(text), findsWidgets, reason: text);
    }
    expect(
      find.textContaining('Create the device again.'),
      findsOneWidget,
      reason: 'how to get it back',
    );
    expect(find.text('Restore'), findsNothing);
  });

  testWidgets('Restore only while it is in the Trash; an error is said in place', (tester) async {
    final h = await open(tester, [
      entry('phone', trashed: {'/h/phone': '/h/.Trash/phone'}),
      entry('tablet', trashed: {'/h/tablet': '/h/.Trash/tablet'}),
    ]);
    h.disk.dir('/h/.Trash/phone');
    h.model.reloadHistory();
    await tester.pump();
    expect(find.text('Restore'), findsOneWidget, reason: 'the tablet has left the Trash');
    expect(find.textContaining('No longer in the Trash'), findsOneWidget);
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not restore it'), findsOneWidget);
    expect(find.text('Restore'), findsOneWidget);
  });

  testWidgets('restored is said', (tester) async {
    await open(tester, [
      entry('phone', trashed: {'/h/phone': '/h/.Trash/phone'}, restored: {'/h/phone'}),
    ]);
    expect(find.text('Restored'), findsOneWidget);
    expect(find.text('Restore'), findsNothing);
  });

  testWidgets('a removal that failed says why', (tester) async {
    await open(tester, [entry('x', error: 'could not remove y')]);
    expect(find.textContaining('could not remove y'), findsOneWidget);
  });

  testWidgets('says when it is kept only until the app is closed', (tester) async {
    final h = Harness(store: Store.open('/dev/null/x'));
    h.model
      ..dismissProblem()
      ..go(Screen.history);
    await pumpApp(tester, h);
    expect(find.textContaining('cannot be saved'), findsOneWidget);
    h.model.go(Screen.settings);
    await tester.pump();
    expect(find.textContaining('cannot be saved'), findsOneWidget);
  });

  for (final (size, scale) in fits) {
    testWidgets('fits $size at text size $scale', (tester) async {
      final h = await open(tester, [
        for (var i = 0; i < 12; i++)
          entry(
            'Project with a long name $i: dependencies and build output',
            trashed: {'/h/p$i': '/h/.Trash/p$i', '/h/q$i': '/h/.Trash/q$i'},
          ),
      ]);
      h.disk.dir('/h/.Trash/p1');
      await pumpApp(tester, h, size: size, textScale: scale);
    });
  }
}
