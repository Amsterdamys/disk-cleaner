import 'package:disk_cleaner/app/app_model.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/kb/rule.dart';
import 'package:disk_cleaner/engine/verdict/judge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app.dart';
import '../support/items.dart';

const emulator = Item(
  id: 'android.emulator:~/phone.avd',
  ruleId: 'android.emulator',
  title: 'Emulator: phone',
  category: 'Android emulators and SDK',
  ownerName: 'Android Studio',
  what: 'The storage of the emulator device “phone”.',
  consequence: 'The device and everything installed in it go.',
  cls: ItemClass.state,
  paths: ['/h/.android/avd/phone.avd', '/h/.android/avd/phone.ini'],
  bytes: 11000000000,
  actions: [
    ItemAction(
      id: 'wipe',
      label: 'Wipe its data',
      method: Method.trash,
      paths: ['/h/.android/avd/phone.avd/data'],
      bytes: 8400000000,
    ),
    ItemAction(
      id: 'delete',
      label: 'Delete the device',
      method: Method.trash,
      paths: ['/h/.android/avd/phone.avd', '/h/.android/avd/phone.ini'],
      bytes: 11000000000,
    ),
  ],
  restore: RestoreInfo('Create the device again in Android Studio.', minutes: 2, dataLost: true),
  tier: TierRule(Tier.t2),
  evidence: [Evidence('its settings name this folder', 'phone.ini')],
);

void main() {
  Future<Harness> open(WidgetTester tester, {List<JudgedItem>? items}) async {
    final h = Harness(items: items);
    await h.model.scan();
    h.model.go(Screen.whatCanGo);
    await pumpApp(tester, h);
    return h;
  }

  Finder row(String title) => find.byKey(ValueKey('item-test:$title'));

  testWidgets('filters by shelf; at first everything that may go', (tester) async {
    await open(tester);
    expect(row('Docker cache'), findsOneWidget);
    expect(row('Simulators'), findsNothing, reason: 'not offered');
    expect(find.text('6 things, 58.1 GB'), findsOneWidget);
    for (final (filter, there, gone) in [
      ('temporary', 'Docker cache', 'Emulator: tablet'),
      ('forgotten', 'Emulator: tablet', 'Docker cache'),
      ('look', 'Video files', 'Docker cache'),
      ('stays', 'Simulators', 'Docker cache'),
      ('all', 'Docker cache', 'Simulators'),
    ]) {
      await tester.tap(find.byKey(ValueKey('filter-$filter')));
      await tester.pump();
      expect(row(there), findsOneWidget, reason: filter);
      expect(row(gone), findsNothing, reason: filter);
    }
  });

  testWidgets('many things of one kind are one row, explained and planned together', (
    tester,
  ) async {
    final h = await open(
      tester,
      items: [
        for (var i = 0; i < 12; i++)
          judged(item('tmp$i', size: .1, category: 'Temp and crash files'), Tier.t0),
        judged(item('Docker cache', size: .5, category: 'Docker'), Tier.t0),
      ],
    );
    expect(find.text('Old temporary files'), findsWidgets);
    expect(row('tmp3'), findsNothing, reason: 'closed at first');
    expect(find.textContaining('programs that have finished or crashed'), findsOneWidget);
    await tester.tap(find.text('Add all 12 to the plan · 1.2 GB'));
    await tester.pump();
    expect(h.model.plan!.selected, hasLength(12));
    expect(find.text('All in the plan'), findsOneWidget);
    await tester.tap(find.text('Take them out'));
    await tester.pump();
    expect(h.model.plan!.selected, isEmpty);
    await tester.tap(find.byKey(const ValueKey('group:temporary:Temp and crash files')));
    await tester.pump();
    expect(row('tmp3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('group:temporary:Temp and crash files')));
    await tester.pump();
    expect(row('tmp3'), findsNothing);
  });

  testWidgets('big things come first, tiny ones are behind one line', (tester) async {
    final h = await open(
      tester,
      items: [
        judged(item('packages', size: 16), Tier.t0),
        judged(item('build', size: .0045, category: 'Docker'), Tier.t0),
        judged(item('old notes', size: .0089, cls: ItemClass.state, category: 'App data'), Tier.t1),
        judged(
          item('phone', size: 94, cls: ItemClass.state, category: 'Android emulators and SDK'),
          Tier.t2,
        ),
      ],
    );
    double top(String key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy;
    expect(top('heading-temporary'), lessThan(top('heading-look')));
    expect(top('heading-look'), lessThan(top('heading-forgotten')));
    expect(row('build'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('smaller-temporary')));
    await tester.pump();
    expect(row('build'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('smaller-temporary')));
    await tester.pump();
    expect(row('build'), findsNothing);

    h.model.filter(search: 'build');
    await tester.pump();
    expect(row('build'), findsOneWidget, reason: 'a search shows what it finds');
    h.model.openItem('test:build');
    await tester.pump();
    expect(row('build'), findsOneWidget, reason: 'so does asking for it');
  });

  testWidgets('searches by name, owner and path', (tester) async {
    await open(
      tester,
      items: [
        judged(emulator, Tier.t2),
        judged(item('npm cache', paths: ['/h/.npm/x']), Tier.t0),
      ],
    );
    for (final (words, there) in [
      ('EMUL', true), ('android studio', true), ('phone.avd', true), ('.npm', false), //
    ]) {
      await tester.enterText(find.byType(TextField), words);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('item-android.emulator:~/phone.avd')),
        there ? findsOneWidget : findsNothing,
        reason: words,
      );
      expect(row('npm cache'), there ? findsNothing : findsOneWidget, reason: words);
    }
  });

  testWidgets('nothing matches: says so and clears', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    expect(find.text('Nothing matches'), findsOneWidget);
    await tester.tap(find.text('Show everything'));
    await tester.pump();
    expect(row('Docker cache'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
  });

  testWidgets('a category from the overview shows its things, also those not offered', (
    tester,
  ) async {
    final h = await open(tester);
    h.model.openCategory('iOS simulators');
    await tester.pump();
    expect(row('Simulators'), findsOneWidget);
    expect(row('Docker cache'), findsNothing);
    await tester.tap(find.byTooltip('Show all categories'));
    await tester.pump();
    expect(row('Docker cache'), findsOneWidget);
  });

  testWidgets('arrow keys move the selection', (tester) async {
    final h = await open(tester);
    await tester.tap(row('Docker cache'));
    await tester.pump();
    expect(h.model.selectedId, 'test:Docker cache');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(h.model.selectedId, 'test:Idle project');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(h.model.selectedId, 'test:Docker cache');
  });

  testWidgets('the card says what it is, what happens, and the way back', (tester) async {
    final h = await open(tester, items: [judged(emulator, Tier.t2, 'last used today')]);
    for (final text in [
      'The storage of the emulator device “phone”.',
      'If you remove it',
      'The device and everything installed in it go.',
      'To get it back',
      'Check first',
      'last used today',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    expect(
      find.textContaining('Restore it from History while it is in the Trash.'),
      findsOneWidget,
    );
    expect(find.textContaining('about 2 minutes'), findsOneWidget);
    expect(find.textContaining('What was in it is lost'), findsOneWidget);

    expect(find.text('phone.ini'), findsNothing, reason: 'evidence is closed at first');
    await tester.tap(find.text('Evidence (1)'));
    await tester.pumpAndSettle();
    expect(find.text('its settings name this folder'), findsOneWidget);
    expect(find.text('phone.ini'), findsOneWidget);

    await tester.ensureVisible(find.text('Files (2)'));
    await tester.tap(find.text('Files (2)'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Show in Finder').first);
    await tester.tap(find.byTooltip('Show in Finder').first);
    expect(h.platform.revealed, ['/h/.android/avd/phone.avd']);
  });

  testWidgets('one button per action, with its size and what happens to it', (tester) async {
    final h = await open(
      tester,
      items: [judged(emulator, Tier.t2), judged(item('cache'), Tier.t0)],
    );
    await tester.tap(find.byKey(ValueKey('item-${emulator.id}')));
    await tester.pump();
    expect(find.text('Wipe its data · 8.4 GB to Trash'), findsOneWidget);
    await tester.tap(find.text('Delete the device · 11.0 GB to Trash'));
    await tester.pump();
    expect(h.model.plannedAction(emulator)!.id, 'delete');
    expect(h.model.screen, Screen.whatCanGo, reason: 'adding does not take you away');
    expect(find.text('In the plan'), findsWidgets);
    expect(h.platform.trashed, isEmpty);
    await tester.tap(find.text('Take it out'));
    await tester.pump();
    expect(h.model.plannedAction(emulator), isNull);

    await tester.tap(row('cache'));
    await tester.pump();
    expect(find.text('Remove it · 1.0 GB deleted'), findsOneWidget);
  });

  testWidgets('a thing that is not offered says why and has no button', (tester) async {
    final h = await open(tester, items: [judged(emulator, Tier.notOffered, 'in use by qemu')]);
    h.model.openItem(emulator.id);
    await tester.pump();
    expect(find.text('Leave alone'), findsWidgets);
    expect(find.text('in use by qemu'), findsWidgets);
    expect(find.textContaining('to Trash'), findsNothing);
  });

  testWidgets('never touch asks once, then updates', (tester) async {
    final h = await open(tester);
    h.disk.dir('/h/code/Docker cache');
    await tester.tap(row('Docker cache'));
    await tester.pump();
    await tester.tap(find.text('Never touch this'));
    await tester.pumpAndSettle();
    expect(h.model.settings.neverTouch, isEmpty);
    await tester.tap(find.text('Protect it'));
    await tester.pumpAndSettle();
    expect(h.model.settings.neverTouch, ['/h/code/Docker cache']);
    expect(find.text('you chose to never touch it'), findsWidgets);
  });

  testWidgets('before a scan it says where to start', (tester) async {
    final h = Harness();
    h.model.go(Screen.whatCanGo);
    await pumpApp(tester, h);
    await tester.tap(find.text('Scan this Mac'));
    await tester.pumpAndSettle();
    expect(row('Docker cache'), findsOneWidget);
  });

  for (final (size, scale) in fits) {
    testWidgets('fits $size at text size $scale', (tester) async {
      final h = Harness(items: [judged(emulator, Tier.t2, 'last used today'), ...exampleItems()]);
      await h.model.scan();
      h.model.openItem(emulator.id);
      await pumpApp(tester, h, size: size, textScale: scale);
      h.model.openCategory('Project dependencies and build output');
      await tester.pumpAndSettle();
    });
  }
}
