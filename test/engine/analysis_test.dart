import 'package:disk_cleaner/engine/analysis.dart';
import 'package:disk_cleaner/engine/disk/bulk_disk_reader.dart';
import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/evidence/open_files.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/kb/paths.dart';
import 'package:disk_cleaner/engine/platform/platform_services.dart';
import 'package:disk_cleaner/engine/platform/process_runner.dart';
import 'package:disk_cleaner/engine/scan/scanner.dart';
import 'package:disk_cleaner/engine/store/store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/kb.dart';
import '../support/recognise.dart';
import '../support/temp.dart';

/// Git ignores everything; one program has Docker's file open.
class Runner extends FakeGit {
  @override
  Future<RunResult> run(
    String tool,
    List<String> args, {
    String? cwd,
    String? input,
    Duration limit = const Duration(seconds: 10),
  }) async {
    if (tool == 'lsof')
      return const RunResult(
        stdout:
            'p1\nccom.docker.backend\nn/h/Library/Containers/com.docker.docker/Data/Docker.raw\n',
      );
    if (tool == 'ps') return const RunResult();
    return super.run(tool, args, cwd: cwd, input: input, limit: limit);
  }
}

FakeDisk home() {
  final d = FakeDisk();
  void project(String name, int days) {
    for (final f in ['.git/HEAD', '.git/index', 'package.json']) {
      d.file('/h/code/$name/$f', 100, modified: daysAgo(days));
    }
    d
      ..file('/h/code/$name/node_modules/x', 1 * gb, modified: daysAgo(days))
      ..dir('/h/code/$name/.git', modified: daysAgo(days))
      ..dir('/h/code/$name/node_modules', modified: daysAgo(days));
  }

  project('old-shop', 200);
  project('new-shop', 2);
  return d
    ..file('/h/.android/avd/tablet.avd/userdata-qemu.img', 4 * gb, modified: daysAgo(120))
    ..file('/h/.android/avd/phone.avd/userdata-qemu.img', 11 * gb, modified: daysAgo(2))
    ..file('/h/.npm/_cacache/x', 1 * gb)
    ..file('/h/Library/Containers/com.docker.docker/Data/Docker.raw', 64 * gb)
    ..file('/h/lab/out/x', 2 * gb)
    ..file('/h/.ssh/id_x', 5 * mb)
    ..dir('/h/closed', readable: false);
}

AnalysisInput input({int used = 100 * gb, String? storeFolder}) => AnalysisInput(
  reader: home,
  isolates: 0,
  runner: Runner.new,
  paths: userPaths,
  settings: const Settings(),
  volume: VolumeFacts(total: 500 * gb, free: 500 * gb - used),
  apps: const [],
  ruleTexts: ruleTexts(),
  appData: '/h/Library/Application Support/x',
  now: now,
  storeFolder: storeFolder,
);

void main() {
  late Analysis a;
  setUpAll(() async => a = await analyseHere(input()));
  Tier tier(String title) => a.items.singleWhere((j) => j.item.title.contains(title)).verdict.tier;

  test('every thing gets the right tier', () {
    expect(tier('old-shop: dependencies'), Tier.t0);
    expect(tier('new-shop: dependencies'), Tier.t2);
    expect(tier('npm cache'), Tier.t0);
    expect(tier('emulator: tablet'), Tier.t1);
    expect(tier('emulator: phone'), Tier.t2);
    expect(tier('Docker data'), Tier.notOffered);
    expect(a.items.singleWhere((j) => j.item.title == 'out in lab').verdict.tier, Tier.t2);
    final docker = a.items.singleWhere((j) => j.item.title == 'Docker data');
    expect(docker.verdict.reason, 'in use by com.docker.backend');
  });

  test('keys are in no item', () {
    expect(a.items.expand((j) => j.item.paths).where((p) => p.contains('.ssh')), isEmpty);
  });

  test('totals are the sum of what the plan would take', () {
    expect(a.totals, {Tier.t0: 2 * gb, Tier.t1: 4 * gb, Tier.t2: 14 * gb});
  });

  test('categories add up, biggest first', () {
    expect(
      a.categories.fold(0, (s, c) => s + c.bytes),
      a.items.fold(0, (s, j) => s + j.item.bytes),
    );
    expect(a.categories.first.name, 'Docker');
    expect(a.categories.first.canGo, isEmpty);
    final android = a.categories.singleWhere((c) => c.name.startsWith('Android'));
    expect(android.canGo, {Tier.t1: 4 * gb, Tier.t2: 11 * gb});
    expect(android.line, '2 things, 1 not used for 120 days');
    final projects = a.categories.singleWhere((c) => c.name.startsWith('Project dep'));
    expect(projects.line, '2 projects, 1 of them idle');
  });

  test('what was not read is shown, never below zero', () async {
    final counted = a.tree.fold(0, (s, r) => s + r.bytes);
    expect(a.unreadBytes, 100 * gb - counted);
    expect(a.unreadable, ['/h/closed']);
    expect((await analyseHere(input(used: 1 * gb))).unreadBytes, 0);
  });

  test('the tree names the items in it', () {
    TreeRow find(List<TreeRow> rows, String path) {
      for (final r in rows) {
        if (r.path == path) return r;
        if (path.startsWith('${r.path}/')) return find(r.children, path);
      }
      throw StateError('no $path');
    }

    final npm = find(a.tree, '/h/.npm/_cacache');
    expect([npm.tier, npm.itemId], [Tier.t0, 'npm.cache:~/.npm/_cacache']);
    final h = find(a.tree, '/h');
    expect(h.itemId, isNull);
    final sizes = h.children.map((c) => c.bytes).toList();
    expect(sizes, [...sizes]..sort((a, b) => b.compareTo(a)));
    expect(h.children.map((c) => c.bytes), everyElement(greaterThanOrEqualTo(500 * mb)));
  });

  test('saves the scan', () async {
    final dir = tempDir().path;
    final r = await analyseHere(input(storeFolder: dir));
    expect(r.historyProblem, isNull);
    final s = Store.open(dir);
    addTearDown(s.close);
    expect(s.scans().single.used, 100 * gb);
    expect(s.countItems(), r.items.length);
  });

  test('works in an isolate of its own, reports progress, can be cancelled', () async {
    final dir = tempDir().path;
    for (var i = 0; i < 50; i++) {
      writeBytes('$dir/code/d$i/x', 1000);
    }
    AnalysisInput real() => AnalysisInput(
      reader: BulkDiskReader.new,
      isolates: 2,
      runner: FakeProcessRunner.new,
      paths: UserPaths(home: dir, temp: '', cache: '', uid: 501, variables: {'~': dir}),
      settings: const Settings(),
      volume: const VolumeFacts(total: 100, free: 50),
      apps: const [],
      ruleTexts: ruleTexts(),
      appData: '$dir/x',
      now: DateTime.now(),
      roots: [dir],
    );
    final progress = <ScanProgress>[];
    final r = await analyse(real(), onProgress: progress.add);
    expect(r.items, isEmpty);
    expect(progress, isNotEmpty);
    final cancel = CancelToken();
    final running = analyse(real(), cancel: cancel);
    cancel.cancel();
    await expectLater(running, throwsA(isA<ScanCancelled>()));
  });

  test('without lsof nothing is called safe', () async {
    final r = await analyseHere(
      AnalysisInput(
        reader: home,
        isolates: 0,
        runner: FakeGit.new,
        paths: userPaths,
        settings: const Settings(),
        volume: const VolumeFacts(total: 5, free: 1),
        apps: const [],
        ruleTexts: ruleTexts(),
        appData: '/h/x',
        now: now,
      ),
    );
    expect(r.items.map((j) => j.verdict.tier), isNot(contains(Tier.t0)));
    expect(OpenFiles.lsofArgs, isNotEmpty);
  });

  test('progress only grows, from what the last scan counted, and names the step', () async {
    final seen = <ScanProgress>[];
    final a = await analyseHere(input(), onProgress: seen.add);
    expect(a.files, greaterThan(5));
    expect(seen.last.share, 1);
    for (final (i, p) in seen.indexed) {
      expect(p.share, inInclusiveRange(i == 0 ? 0 : seen[i - 1].share, 1));
    }
    expect(seen.map((p) => p.step).toSet(), ScanStep.values.toSet());
    final reading = seen.where((p) => p.step == ScanStep.reading);
    expect(reading.last.share, lessThanOrEqualTo(.6));
  });

  test('after a run the result is made smaller, not read again', () async {
    final a = await analyseHere(input());
    final build = a.items.firstWhere((j) => j.item.title.startsWith('old-shop: dep'));
    final npm = a.items.firstWhere((j) => j.item.ruleId == 'npm.cache');
    final b = a.after({
      build.item.id: build.item.actions.single,
      npm.item.id: npm.item.actions.single,
    }, const VolumeFacts(total: 500 * gb, free: 402 * gb));
    expect(b.items.map((j) => j.item.id), isNot(contains(build.item.id)));
    expect(b.items, hasLength(a.items.length - 2));
    expect([b.volume.free, b.finished, b.unreadBytes], [402 * gb, a.finished, a.unreadBytes]);
    expect(b.tree.first.bytes, a.tree.first.bytes - build.item.bytes - npm.item.bytes);
  });

  test('a part that went leaves the rest, with nothing more to remove', () async {
    final a = await analyseHere(input());
    final phone = a.items.firstWhere((j) => j.item.title.contains('phone')).item;
    final part = ItemAction(
      id: 'x',
      label: 'x',
      method: Method.trash,
      paths: phone.paths,
      bytes: 4 * gb, //
    );
    final left = a.after({phone.id: part}, a.volume).items.firstWhere((j) => j.item.id == phone.id);
    expect(left.item.bytes, phone.bytes - 4 * gb);
    expect([left.verdict.tier, left.verdict.reason], [Tier.notOffered, 'already cleaned']);
  });
}
