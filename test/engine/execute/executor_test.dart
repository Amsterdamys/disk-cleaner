import 'dart:io';

import 'package:disk_cleaner/engine/disk/bulk_disk_reader.dart';
import 'package:disk_cleaner/engine/evidence/open_files.dart';
import 'package:disk_cleaner/engine/evidence/usage.dart';
import 'package:disk_cleaner/engine/execute/executor.dart';
import 'package:disk_cleaner/engine/guard/guard.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/kb/paths.dart';
import 'package:disk_cleaner/engine/kb/rule.dart';
import 'package:disk_cleaner/engine/plan/plan.dart';
import 'package:disk_cleaner/engine/plan/solver.dart';
import 'package:disk_cleaner/engine/platform/platform_services.dart';
import 'package:disk_cleaner/engine/platform/process_runner.dart';
import 'package:disk_cleaner/engine/store/store.dart';
import 'package:disk_cleaner/engine/verdict/judge.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_platform.dart';
import '../../support/git.dart';
import '../../support/items.dart';
import '../../support/temp.dart';

/// Real git; what is open is decided by the test.
class Runner implements ProcessRunner {
  final _real = SystemProcessRunner();
  String lsof = 'p1\ncother\nn/x\n', comm = '', args = '';
  bool noLsof = false;

  @override
  Future<RunResult> run(
    String tool,
    List<String> a, {
    String? cwd,
    String? input,
    Duration limit = const Duration(seconds: 10),
  }) async {
    if (tool == 'lsof') return noLsof ? const RunResult(missing: true) : RunResult(stdout: lsof);
    if (tool == 'ps') return RunResult(stdout: '$a' == '${OpenFiles.commArgs}' ? comm : args);
    if (tool == 'tmutil') return const RunResult();
    return _real.run(tool, a, cwd: cwd, input: input, limit: limit);
  }
}

class World {
  World() {
    home = tempDir().path;
    Directory('$home/.Trash').createSync();
    platform = FakePlatform(trashFolder: '$home/.Trash');
    addTearDown(store.close);
  }

  late final String home;
  late final FakePlatform platform;
  final run = Runner();
  Store store = Store.memory();
  final disk = BulkDiskReader();

  /// Makes a folder with one file of [kb] kilobytes and an item for it.
  JudgedItem thing(
    String name, {
    Tier tier = Tier.t0,
    ItemClass cls = ItemClass.cache,
    int kb = 100,
    Method? method,
    bool checkGit = false,
    HeldBy held = const HeldBy(),
  }) {
    writeBytes('$home/code/$name/f', kb * 1000);
    return judged(
      item(
        name,
        cls: cls,
        method: method,
        paths: ['$home/code/$name'],
        size: kb / 1e6,
        checkGit: checkGit,
        held: held,
      ),
      tier,
    );
  }

  Plan plan(List<JudgedItem> items, {bool all = true}) {
    final p = makePlan(items, 0, disk, DateTime.now());
    if (all) {
      for (final r in p.rows) {
        r.selected = true;
      }
    }
    return p;
  }

  Future<RunReport> go(
    Plan p, {
    bool dryRun = false,
    void Function(int, int, String)? onProgress,
  }) => Executor(
    guard: Guard(
      UserPaths(home: home, temp: '', cache: '', uid: 501, variables: const {}),
      appData: '$home/Library/Application Support/x',
    ),
    disk: disk,
    runner: run,
    platform: platform,
    store: store,
    home: home,
  ).run(p, dryRun: dryRun, onProgress: onProgress);

  bool exists(String name) =>
      FileSystemEntity.typeSync('$home/code/$name', followLinks: false) !=
      FileSystemEntityType.notFound;

  List<String> listing() =>
      (Directory(home).listSync(recursive: true, followLinks: false).map((f) => f.path).toList()
        ..sort());
}

void main() {
  late World w;
  setUp(() => w = World());

  test('deletes a cache, trashes state, and records both', () async {
    final r = await w.go(
      w.plan([w.thing('cache'), w.thing('phone', cls: ItemClass.state, tier: Tier.t1)]),
    );
    expect(r.rows.map((r) => [r.skipped, r.error]), everyElement([null, null]));
    expect([w.exists('cache'), w.exists('phone')], [false, false]);
    expect(File('${w.home}/.Trash/phone/f').existsSync(), isTrue);
    final h = {for (final e in w.store.history()) e.title: e};
    expect(h['cache']!.trashed, isEmpty);
    expect(h['phone']!.trashed, {'${w.home}/code/phone': '${w.home}/.Trash/phone'});
    expect(h['phone']!.reason, 'because');
  });

  Future<void> refused(Plan p, String reason, String stays) async {
    final r = await w.go(p);
    expect(r.rows.single.skipped, contains(reason));
    expect(r.rows.single.freed, 0);
    expect(w.exists(stays), isTrue);
    expect(w.store.history(), isEmpty);
    expect(w.platform.trashed, isEmpty);
  }

  test('a folder swapped for a link after planning is refused', () async {
    writeBytes('${w.home}/precious/f', 10);
    final p = w.plan([w.thing('a')]);
    Directory('${w.home}/code/a').deleteSync(recursive: true);
    Link('${w.home}/code/a').createSync('${w.home}/precious');
    await refused(p, 'changed since the plan', 'a');
    expect(File('${w.home}/precious/f').existsSync(), isTrue);
  });

  test('a parent that became a link out of the root is refused', () async {
    final outside = tempDir().path;
    final p = w.plan([w.thing('a')]);
    Directory('${w.home}/code').renameSync('$outside/code');
    Link('${w.home}/code').createSync('$outside/code');
    await refused(p, 'outside', 'a');
  });

  test('grown by more than 10% is skipped: changed since the plan', () async {
    final p = w.plan([w.thing('a')]);
    writeBytes('${w.home}/code/a/new', 50000);
    await refused(p, 'changed since the plan', 'a');
  });

  test('opened after planning is skipped', () async {
    final p = w.plan([w.thing('a')]);
    w.run.lsof = 'p9\ncpostgres\nn${w.home}/code/a/f\n';
    await refused(p, 'in use by postgres', 'a');
  });

  test('started after planning is skipped', () async {
    final p = w.plan([w.thing('a', held: const HeldBy(processName: 'qemu-*'))]);
    w.run.comm = '7 /bin/qemu-arm\n';
    await refused(p, 'running', 'a');
  });

  test('when open files cannot be listed, only what the person ticked themselves runs', () async {
    final p = w.plan([w.thing('a'), w.thing('b', tier: Tier.t2)]);
    w.run.noLsof = true;
    final r = await w.go(p);
    expect(r.rows.first.skipped, 'could not check whether it is in use');
    expect([w.exists('a'), w.exists('b')], [true, false]);
  });

  test('a temp folder with an unpushed repository is skipped', () async {
    final j = w.thing('scratch', checkGit: true);
    git('${w.home}/code/scratch', ['init', '-q', 'deep/work']);
    writeBytes('${w.home}/code/scratch/deep/work/new', 10);
    await refused(w.plan([j]), 'unpushed work', 'scratch');
  });

  test('a state item holding an unpushed repository is skipped', () async {
    final j = w.thing('phone', cls: ItemClass.state, tier: Tier.t2);
    git('${w.home}/code/phone', ['init', '-q', 'work']);
    await refused(w.plan([j]), 'unpushed work', 'phone');
  });

  test('a pushed repository in it is no obstacle', () async {
    final j = w.thing('scratch', checkGit: true);
    pushedRepo('${w.home}/code/scratch');
    Directory('${w.home}/code/scratch/server.git').renameSync('${w.home}/server.git');
    git('${w.home}/code/scratch/work', ['remote', 'set-url', 'origin', '${w.home}/server.git']);
    final r = await w.go(w.plan([j]));
    expect(r.rows.single.skipped, isNull);
    expect(w.exists('scratch'), isFalse);
  });

  test('vanished paths are done, with 0 freed', () async {
    final p = w.plan([w.thing('a')]);
    Directory('${w.home}/code/a').deleteSync(recursive: true);
    final r = await w.go(p);
    expect([r.rows.single.skipped, r.rows.single.error, r.rows.single.freed], [null, null, 0]);
  });

  test('a failure does not stop the run', () async {
    final p = w.plan([
      w.thing('a', cls: ItemClass.state, tier: Tier.t1, kb: 300),
      w.thing('b', cls: ItemClass.state, tier: Tier.t1),
    ]);
    w.platform.beforeTrash = (path) {
      if (path.endsWith('/a')) throw StateError('broken');
    };
    final r = await w.go(p);
    expect(r.rows.map((r) => r.error != null), [true, false]);
    expect([w.exists('a'), w.exists('b')], [true, false]);
    expect(w.store.history().singleWhere((e) => e.title == 'a').error, contains('broken'));
  });

  test('dry run gives the same rows and touches nothing', () async {
    final p = w.plan([
      w.thing('a'),
      w.thing('b', cls: ItemClass.state, tier: Tier.t1),
      w.thing('used'),
    ]);
    w.run.lsof = 'p9\ncnode\nn${w.home}/code/used/f\n';
    final before = w.listing();
    final dry = await w.go(p, dryRun: true);
    expect(w.listing(), before);
    expect(w.store.history(), isEmpty);
    expect(dry.dryRun, isTrue);
    final real = await w.go(p);
    String line(RowResult r) => '${r.row.item.item.title} ${r.expected} ${r.skipped} ${r.error}';
    expect(dry.rows.map(line), real.rows.map(line));
  });

  test('order: Trash first, then T0, T1, T2, biggest first', () async {
    writeBytes('${w.home}/.Trash/old', 10);
    final trash = judged(
      item(
        'Trash',
        cls: ItemClass.personal,
        method: Method.emptyTrash,
        paths: ['${w.home}/.Trash'],
      ),
      Tier.t1,
    );
    final titles = <String>[];
    await w.go(
      w.plan([
        w.thing('t2', tier: Tier.t2),
        w.thing('t1', tier: Tier.t1, cls: ItemClass.state),
        w.thing('small'),
        w.thing('large', kb: 900),
        trash,
      ]),
      onProgress: (done, total, title) => titles.add('$done/$total $title'),
    );
    expect(titles, ['0/5 Trash', '1/5 large', '2/5 small', '3/5 t1', '4/5 t2']);
    expect(File('${w.home}/.Trash/old').existsSync(), isFalse);
    expect(File('${w.home}/.Trash/t1/f').existsSync(), isTrue, reason: 'this run put it there');
  });

  test('emptying the Trash removes its entries, keeps the folder, touches nothing else', () async {
    writeBytes('${w.home}/.Trash/a/b', 10);
    writeBytes('${w.home}/precious', 10);
    Link('${w.home}/.Trash/l').createSync('${w.home}/precious');
    await w.go(
      w.plan([
        judged(
          item(
            'Trash',
            cls: ItemClass.personal,
            method: Method.emptyTrash,
            paths: ['${w.home}/.Trash'],
          ),
          Tier.t1,
        ),
      ]),
    );
    expect(Directory('${w.home}/.Trash').listSync(), isEmpty);
    expect(File('${w.home}/precious').existsSync(), isTrue);
  });

  test('history is written after each path, not at the end', () async {
    writeBytes('${w.home}/code/one', 10);
    writeBytes('${w.home}/code/two', 10);
    final j = judged(
      item('pair', cls: ItemClass.state, paths: ['${w.home}/code/one', '${w.home}/code/two']),
      Tier.t1,
    );
    late List<HistoryEntry> atSecond;
    w.platform.beforeTrash = (path) {
      if (path.endsWith('/two')) atSecond = w.store.history();
    };
    await w.go(w.plan([j]));
    expect(atSecond.single.trashed, {'${w.home}/code/one': '${w.home}/.Trash/one'});
    expect(w.store.history().single.trashed, hasLength(2));
  });

  test('a store that cannot write does not stop the run', () async {
    w.store.limitSizeForTest();
    HistoryEntry filler(int length) => HistoryEntry(
      time: DateTime(2026),
      title: 'x' * length,
      reason: '',
      method: Method.trash,
      paths: const [],
      expected: 0,
      freed: 0,
    );
    for (final length in [500, 1]) {
      while (w.store.addHistory(filler(length)) != null) {}
    }
    final r = await w.go(w.plan([w.thing('a')]));
    expect(w.exists('a'), isFalse);
    expect(r.historyProblem, contains('full'));
  });

  test('a store that is only in memory is said in the report', () async {
    w.store = Store.open('/dev/null/x');
    addTearDown(w.store.close);
    final r = await w.go(w.plan([w.thing('phone', cls: ItemClass.state, tier: Tier.t1)]));
    expect(r.historyProblem, contains('cannot be saved'));
  });

  test('safe because unchanged for a day: not when something in it is newer now', () async {
    JudgedItem scratch(String name) {
      writeBytes(
        '${w.home}/code/$name/f',
        900000,
      ).setLastModifiedSync(DateTime.now().subtract(const Duration(days: 3)));
      return judged(
        item(
          name,
          paths: ['${w.home}/code/$name'],
          size: 900 / 1e6,
          tier: const TierRule(Tier.t2, {Tier.t0: TierWhen(unchangedHours: 24)}),
        ),
        Tier.t0,
      );
    }

    final p = w.plan([scratch('still'), scratch('busy')]);
    writeBytes('${w.home}/code/busy/sub/new', 1000);
    final r = await w.go(p);
    expect(
      {for (final x in r.rows) x.row.item.item.title: x.skipped},
      {'still': null, 'busy': 'something in it changed in the last 24 hours'},
    );
    expect([w.exists('still'), w.exists('busy')], [false, true]);
  });

  test('not used for 90 days: not when something in it is newer now', () async {
    writeBytes(
      '${w.home}/code/dev/f',
      900000,
    ).setLastModifiedSync(DateTime.now().subtract(const Duration(days: 200)));
    final p = w.plan([
      judged(
        item(
          'dev',
          cls: ItemClass.state,
          paths: ['${w.home}/code/dev'],
          size: 900 / 1e6,
          tier: const TierRule(Tier.t2, {Tier.t1: TierWhen(unusedDays: 90)}),
        ),
        Tier.t1,
      ),
    ]);
    writeBytes('${w.home}/code/dev/log', 10);
    await refused(p, 'something in it changed in the last 90 days', 'dev');
  });

  test('empty at the end removes only what this run trashed', () async {
    writeBytes('${w.home}/.Trash/older', 10);
    final p = w.plan([w.thing('phone', cls: ItemClass.state, tier: Tier.t1)])..emptyAtEnd = true;
    expect((await w.go(p)).emptied, isTrue);
    expect(Directory('${w.home}/.Trash').listSync().map((f) => f.path), ['${w.home}/.Trash/older']);
    final h = w.store.history().single;
    expect(h.trashed, isEmpty, reason: 'there is nothing left to restore');
    expect(h.error, isNull);
  });

  test('unselected rows are never touched', () async {
    final p = w.plan([w.thing('a'), w.thing('b', tier: Tier.t2)], all: false);
    final r = await w.go(p);
    expect(r.rows, hasLength(1));
    expect(w.exists('b'), isTrue);
  });

  test('free space is measured, not added up', () async {
    var free = 10 * 1000000000;
    w.platform.facts = () {
      final f = VolumeFacts(total: 100 * 1000000000, free: free);
      if (!w.exists('a')) free = 12 * 1000000000;
      return VolumeFacts(total: f.total, free: free);
    };
    final r = await w.go(w.plan([w.thing('a')]));
    expect(
      [r.freeBefore, r.freeAfter, r.rows.single.freed],
      [10000000000, 12000000000, 2000000000],
    );
    expect(r.gap, isNull);
  });

  group('worktrees', () {
    late String repo, tree;

    setUp(() {
      repo = pushedRepo((Directory('${w.home}/code')..createSync()).path);
      tree = '$repo-fix';
      git(repo, ['worktree', 'add', '-q', '-b', 'fix', tree]);
      writeBytes('$tree/a.txt', 50000);
      git(tree, ['commit', '-qam', 'only here']);
    });

    JudgedItem copy({Method method = Method.worktree}) {
      final base = item('fix', cls: ItemClass.build, method: method, paths: [tree], size: .001);
      return judged(
        Item(
          id: base.id,
          ruleId: 'git.worktree',
          title: base.title,
          category: 'Git worktrees',
          ownerName: 'x',
          what: base.what,
          consequence: base.consequence,
          cls: method == Method.trash ? ItemClass.state : ItemClass.build,
          paths: base.paths,
          bytes: base.bytes,
          actions: base.actions,
          restore: base.restore,
          tier: const TierRule(Tier.t2),
          worktreeOf: repo,
        ),
        Tier.t2,
      );
    }

    Future<RowResult> go(JudgedItem j) async => (await w.go(w.plan([j]))).rows.single;

    test('git removes a clean one, and the branch stays', () async {
      final r = await go(copy());
      expect([r.skipped, r.error], [null, null]);
      expect(Directory(tree).existsSync(), isFalse);
      expect(git(repo, ['worktree', 'list']).trim().split('\n'), hasLength(1));
      expect(git(repo, ['log', '-1', '--format=%s', 'fix']).trim(), 'only here');
    });

    test('work that came after the scan holds it back', () async {
      File('$tree/new.txt').writeAsStringSync('x');
      expect((await go(copy())).skipped, contains('not committed'));
      expect(File('$tree/new.txt').existsSync(), isTrue);
    });

    test('a file that is only there never goes for good', () async {
      File('$repo/.git/info/exclude').writeAsStringSync('.env\n');
      File('$tree/.env').writeAsStringSync('SECRET=1');
      expect((await go(copy())).skipped, 'files in it exist nowhere else: .env');
      final r = await go(copy(method: Method.trash));
      expect([r.skipped, r.error], [null, null]);
      expect(w.platform.trashed, hasLength(1));
    });

    test('a repository inside it holds it back', () async {
      File('$repo/.git/info/exclude').writeAsStringSync('inner\n');
      Directory('$tree/inner').createSync();
      git('$tree/inner', ['init', '-q']);
      expect((await go(copy())).skipped, isNotNull);
      expect(Directory('$tree/inner').existsSync(), isTrue);
    });

    test('what is no copy of that project any more stays', () async {
      git(repo, ['worktree', 'lock', tree]);
      expect((await go(copy())).skipped, contains('locked'));
      git(repo, ['worktree', 'unlock', tree]);
      File('$tree/.git').deleteSync();
      expect((await go(copy())).skipped, isNotNull);
      expect(File('$tree/a.txt').existsSync(), isTrue);
    });
  });

  test('an app opened after the scan keeps its cache', () async {
    final j = w.thing('Example', held: const HeldBy(ownerRunning: true));
    w.platform.apps = const [RunningApp('x.example', 'Example')];
    expect((await w.go(w.plan([j]))).rows.single.skipped, 'quit Example first');
  });
}
