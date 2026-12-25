import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/evidence/usage.dart';
import 'package:disk_cleaner/engine/guard/guard.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/items/recogniser.dart';
import 'package:disk_cleaner/engine/kb/paths.dart';
import 'package:disk_cleaner/engine/platform/process_runner.dart';

import 'kb.dart';

const userPaths = UserPaths(
  home: '/h',
  temp: '/private/var/folders/xx/yy/T',
  cache: '/private/var/folders/xx/yy/C',
  uid: 501,
  variables: testVariables,
);

final now = DateTime(2026, 6, 30, 12);
DateTime daysAgo(int d) => now.subtract(Duration(days: d));

Guard testGuard([List<String> never = const []]) => Guard(
  userPaths,
  appData: '/h/Library/Application Support/dev.diskcleaner.app',
  neverTouch: never,
);

/// Calls everything ignored that is asked about, except [tracked].
class FakeGit implements ProcessRunner {
  FakeGit({this.tracked = const {}});
  final Set<String> tracked;
  int asked = 0;

  @override
  Future<RunResult> run(
    String tool,
    List<String> args, {
    String? cwd,
    String? input,
    Duration limit = const Duration(seconds: 10),
  }) async {
    if (tool == 'git' && args.first == 'check-ignore') {
      asked++;
      final paths = input!.split('\u0000').where((p) => p.isNotEmpty && !tracked.contains(p));
      return RunResult(
        stdout: paths.map((p) => '$p\u0000').join(),
        exitCode: paths.isEmpty ? 1 : 0,
      );
    }
    if (tool == 'git' && args.first == 'ls-files') return const RunResult();
    return const RunResult(exitCode: 127, missing: true);
  }
}

Future<List<Item>> recogniseOn(
  FakeDisk d, {
  ProcessRunner? run,
  List<RunningApp> apps = const [],
  int candidateBytes = 500 * mb,
}) async => recognise(
  RecogniserInput(
    scan: await scanFake(d),
    rules: realRules(),
    disk: d,
    guard: testGuard(),
    apps: apps,
    run: run ?? FakeGit(),
    now: now,
    paths: userPaths,
    candidateBytes: candidateBytes,
  ),
);

extension Find on List<Item> {
  Item byRule(String id) => singleWhere((i) => i.ruleId == id);
  bool hasRule(String id) => any((i) => i.ruleId == id);
}
