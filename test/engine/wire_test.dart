import 'dart:convert';

import 'package:disk_cleaner/engine/analysis.dart';
import 'package:disk_cleaner/engine/evidence/usage.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/kb/rule.dart';
import 'package:disk_cleaner/engine/platform/platform_services.dart';
import 'package:disk_cleaner/engine/store/store.dart';
import 'package:disk_cleaner/engine/verdict/judge.dart';
import 'package:disk_cleaner/engine/wire.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/kb.dart';
import '../support/recognise.dart';
import '../support/temp.dart';

import 'dart:io';

Analysis full() => Analysis.of(
  finished: now,
  at: daysAgo(1),
  volume: const VolumeFacts(total: 500, free: 40, purgeable: 3),
  files: 1234,
  unreadBytes: 7,
  unreadable: const ['/h/closed'],
  historyProblem: 'x',
  tree: const [
    TreeRow('/h', '/h', 9, [TreeRow('/h/a', 'a', 5, [], itemId: 'i', tier: Tier.t1)]),
  ],
  items: [
    JudgedItem(
      Item(
        id: 'i',
        ruleId: 'r',
        title: 't “é”',
        category: 'Docker',
        ownerName: 'o',
        what: 'w',
        consequence: 'c',
        cls: ItemClass.state,
        paths: const ['/h/a'],
        bytes: 5,
        actions: const [
          ItemAction(
            id: 'a',
            label: 'l',
            method: Method.worktree,
            paths: ['/h/a'],
            bytes: 5, //
            keep: ['k'],
            sizes: {'/h/a': 6},
          ),
        ],
        restore: const RestoreInfo('back', minutes: 3, dataLost: true),
        tier: const TierRule(Tier.t2, {
          Tier.t0: TierWhen(unusedDays: 1, unchangedHours: 2, ownedByUser: true),
        }),
        lastUsed: daysAgo(3),
        held: const HeldBy(
          lockFiles: ['f'],
          processName: 'p',
          argsContain: 'q',
          ownerRunning: true,
        ),
        lockFile: 'f',
        candidate: true,
        checkGit: true,
        ownedByUser: false,
        ownerRunningName: 'n',
        worktreeOf: '/h/m',
        refusal: 'no',
        evidence: const [Evidence('e', 's')],
      ),
      const Verdict(Tier.t1, 'why', later: true),
    ),
  ],
);

void main() {
  test('an analysis survives the way through text', () {
    final text = encodeAnalysis(full());
    final back = decodeAnalysis(text);
    expect(encodeAnalysis(back), text);
    expect(back.items.first.verdict.later, isTrue);
    final i = back.items.single.item;
    expect([i.title, i.lastUsed, i.worktreeOf, i.refusal], ['t “é”', daysAgo(3), '/h/m', 'no']);
    expect(i.actions.single.sizes, {'/h/a': 6});
    expect(i.tier.when[Tier.t0]!.unchangedHours, 2);
    expect([i.held.processName, i.held.ownerRunning], ['p', true]);
    expect([back.finished, back.at, back.files], [now, daysAgo(1), 1234]);
    expect(back.tree.single.children.single.tier, Tier.t1);
    expect(back.categories.single.name, 'Docker');
  });

  test('what a scan needs survives it too', () {
    final input = ScanRequest(
      paths: userPaths,
      settings: const Settings(targetBytes: 5, staleDays: 6, candidateBytes: 7, neverTouch: ['/x']),
      volume: const VolumeFacts(total: 9, free: 8),
      apps: const [RunningApp('a.b', 'B')],
      ruleTexts: ruleTexts(),
      appData: '/h/data',
      now: now,
      roots: const ['/h'],
      storeFolder: '/h/store',
      expectedFiles: 77,
    );
    final text = jsonEncode(input.toJson());
    final back = ScanRequest.fromJson(jsonDecode(text) as Map<String, Object?>);
    expect(jsonEncode(back.toJson()), text);
    expect(
      [back.expectedFiles, back.settings.neverTouch, back.paths.uid],
      [
        77,
        ['/x'],
        501,
      ],
    );
  });

  test('the last scan is kept; a damaged or older one is as good as none', () {
    final folder = tempDir().path;
    final saved = SavedScan(folder);
    expect(saved.load(), isNull);
    saved.save(full());
    expect(saved.load()!.files, 1234);
    for (final bad in ['', '{', '{"v":0}', '[]', '{"v":1}']) {
      File('$folder/last-scan.json').writeAsStringSync(bad);
      expect(saved.load(), isNull, reason: bad);
    }
    expect(() => SavedScan('/dev/null/x').save(full()), returnsNormally);
  });
}
