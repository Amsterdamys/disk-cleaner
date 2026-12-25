import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/kb/rule.dart';
import 'package:disk_cleaner/engine/kb/rule_loader.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/kb.dart';

const good = r'''
version: 3
rules:
  - id: android.avd
    title: "Android emulator: {name}"
    category: Android emulators and SDK
    owner: { id: android-emulator, name: Android Studio }
    match:
      path: "~/.android/avd/{name}.avd"
      also: ["~/.android/avd/{name}.ini"]
    class: state
    what: "The storage of the emulator “{name}”."
    consequence: "The device is gone."
    restore: { text: "Create it again.", minutes: 2, data_lost: true }
    in_use:
      - lock_files: ["*.lock"]
      - process: { name: "qemu-system-*", args_contain: "{name}" }
    check_git: true
    actions:
      - { id: wipe, label: Wipe its data, method: trash, paths: ["userdata-qemu.img*"] }
      - { id: delete, label: Delete the device, method: trash, keep: [notes] }
    tier: { default: T2, T1_when: { unused_days: 90 } }
''';

RuleSet load(String text) => loadRules({'a.yaml': text}, testVariables);

void main() {
  test('reads every field', () {
    final set = load(good);
    final r = set.rules.single;
    expect(r.id, 'android.avd');
    expect(r.cls, ItemClass.state);
    expect(r.ownerName, 'Android Studio');
    expect(r.also, ['~/.android/avd/{name}.ini'.replaceFirst('~', '/h')]);
    expect(r.restore.minutes, 2);
    expect(r.restore.dataLost, isTrue);
    expect(r.held.lockFiles, ['*.lock']);
    expect(r.held.processName, 'qemu-system-*');
    expect(r.held.argsContain, '{name}');
    expect(r.held.ownerRunning, isFalse);
    expect(r.checkGit, isTrue);
    expect(r.groupAll, isFalse);
    expect(r.actions.map((a) => a.id), ['wipe', 'delete']);
    expect(r.actions.first.paths, ['userdata-qemu.img*']);
    expect(r.actions.last.paths, ['.']);
    expect(r.actions.last.keep, ['notes']);
    expect(r.actions.last.method, Method.trash);
    expect(r.tier.base, Tier.t2);
    expect(r.tier.when[Tier.t1]!.unusedDays, 90);
    expect(set.version, contains('3'));
  });

  test('fills {name} into title and what', () {
    final r = load(good).rules.single;
    expect(fillNames(r.title, {'name': 'phone'}), 'Android emulator: phone');
    expect(fillNames(r.what, {'name': 'phone'}), 'The storage of the emulator “phone”.');
  });

  void rejects(String name, String from, String to, String message) {
    test('rejects $name', () {
      expect(good, contains(from));
      expect(
        () => load(good.replaceFirst(from, to)),
        throwsA(
          isA<RuleError>()
              .having((e) => e.file, 'file', 'a.yaml')
              .having((e) => e.ruleId, 'ruleId', 'android.avd')
              .having((e) => e.message, 'message', contains(message)),
        ),
      );
    });
  }

  rejects('delete on state', 'method: trash, paths', 'method: delete, paths', 'delete');
  rejects(
    'deleteContents on state',
    'method: trash, paths',
    'method: delete_contents, paths',
    'delete',
  );
  rejects('T0 on state', 'default: T2', 'default: T0', 'T0');
  rejects('T0 on state by condition', 'T1_when', 'T0_when', 'T0');
  rejects('**', '{name}.avd"\n', '**"\n', '**');
  rejects('an unknown category', 'category: Android emulators and SDK', 'category: Stuff', 'Stuff');
  rejects('a misspelled field', 'check_git', 'chek_git', 'chek_git');
  rejects('an unknown method', 'method: trash, paths', 'method: burn, paths', 'burn');
  rejects('a missing text', 'consequence: "The device is gone."', 'consequence: ""', 'consequence');

  test('rejects two rules with one id', () {
    expect(
      () => loadRules({'a.yaml': good, 'b.yaml': good}, testVariables),
      throwsA(isA<RuleError>().having((e) => e.message, 'message', contains('twice'))),
    );
  });
}
