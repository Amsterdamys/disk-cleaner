import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/platform/process_runner.dart';
import 'package:disk_cleaner/engine/verdict/judge.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/items.dart';
import '../../support/kb.dart';
import '../../support/recognise.dart';

/// Answers for a project /h/code/shop with the copies in [trees]: path → (branch, status).
class TreeGit extends FakeGit {
  TreeGit(this.trees);
  final Map<String, (String, String)> trees;

  @override
  Future<RunResult> run(
    String tool,
    List<String> args, {
    String? cwd,
    String? input,
    Duration limit = const Duration(seconds: 10),
  }) async {
    if (args.first == 'worktree')
      return RunResult(
        stdout: [
          'worktree /h/code/shop', 'HEAD 1', 'branch refs/heads/main', '', //
          for (final MapEntry(key: path, value: (branch, _)) in trees.entries) ...[
            'worktree $path', 'HEAD 2', 'branch refs/heads/$branch', '', //
          ],
        ].map((l) => '$l\u0000').join(),
      );
    if (args.first == 'status') return RunResult(stdout: trees[cwd]!.$2);
    if (args.first == 'for-each-ref') return const RunResult();
    if (args.first == 'merge-base') return const RunResult(exitCode: 1);
    return super.run(tool, args, cwd: cwd, input: input, limit: limit);
  }
}

void main() {
  FakeDisk disk() => FakeDisk()
    ..file('/h/code/shop/.git/HEAD', 100)
    ..file('/h/code/shop/package.json', 100)
    ..file('/h/code/shop/src/x', 1 * gb);

  void copy(FakeDisk d, String path, {int days = 100}) => d
    ..file('$path/.git', 100, modified: daysAgo(days))
    ..file('$path/package.json', 100, modified: daysAgo(days))
    ..file('$path/src/x', 1 * gb, modified: daysAgo(days))
    ..file('$path/node_modules/x', 2 * gb, modified: daysAgo(days));

  test('a clean copy is one thing, removed by git', () async {
    final d = disk();
    copy(d, '/h/code/shop-fix');
    final items = await recogniseOn(d, run: TreeGit({'/h/code/shop-fix': ('fix', '# x')}));
    final w = items.byRule('git.worktree');
    expect(w.title, 'shop: fix');
    expect(w.category, 'Git worktrees');
    expect(w.bytes, 3 * gb + 200, reason: 'with its packages');
    expect(w.actions.single.method, Method.worktree);
    expect(w.actions.single.paths, ['/h/code/shop-fix']);
    expect(w.worktreeOf, '/h/code/shop');
    expect(w.restore.text, contains('git worktree add'));
    expect(w.refusal, isNull);
    expect(items.where((i) => i.ruleId == 'project.build'), isEmpty);
    expect(items.where((i) => i.ruleId == 'project.source'), hasLength(1));
    expect(judge(w, testGuard(), await openFiles(), now).tier, Tier.t1);
  });

  test('one that was used lately is for the person to judge', () async {
    final d = disk();
    copy(d, '/h/code/shop-fix', days: 3);
    final items = await recogniseOn(d, run: TreeGit({'/h/code/shop-fix': ('fix', '# x')}));
    final v = judge(items.byRule('git.worktree'), testGuard(), await openFiles(), now);
    expect([v.tier, v.reason], [Tier.t2, 'last used 3 days ago']);
  });

  test('with changes it stays, says why, and its packages can still go', () async {
    final d = disk();
    copy(d, '/h/code/shop-fix');
    final items = await recogniseOn(d, run: TreeGit({'/h/code/shop-fix': ('fix', '1 .M a')}));
    final w = items.byRule('git.worktree');
    expect([w.actions, w.refusal], [isEmpty, '1 change in it is not committed']);
    expect(w.bytes, 1 * gb + 200);
    final v = judge(w, testGuard(), await openFiles(), now);
    expect([v.tier, v.reason], [Tier.notOffered, '1 change in it is not committed']);
    expect(items.byRule('project.build').paths, ['/h/code/shop-fix/node_modules']);
  });

  test('files that exist only there go to the Trash with it', () async {
    final d = disk();
    copy(d, '/h/code/shop-fix');
    final items = await recogniseOn(d, run: TreeGit({'/h/code/shop-fix': ('fix', '! .env')}));
    final w = items.byRule('git.worktree');
    expect(w.actions.single.method, Method.trash);
    expect(w.consequence, contains('.env'));
    final v = judge(w, testGuard(), await openFiles(), now);
    expect([v.tier, v.reason], [Tier.t2, 'changed 3 months ago, but only here: .env']);
  });

  test('copies in hidden folders are found, and one inside the project too', () async {
    final d = disk();
    copy(d, '/h/.tool/worktrees/a');
    copy(d, '/h/code/shop/.trees/b');
    final items = await recogniseOn(
      d,
      run: TreeGit({'/h/.tool/worktrees/a': ('a', '# x'), '/h/code/shop/.trees/b': ('b', '# x')}),
    );
    final found = items.where((i) => i.ruleId == 'git.worktree');
    expect(found.map((i) => i.title), unorderedEquals(['shop: a', 'shop: b']));
    expect(items.byRule('project.source').bytes, 1 * gb + 200);
  });

  test('one that holds another project stays', () async {
    final d = disk();
    copy(d, '/h/code/shop-fix');
    d
      ..file('/h/code/shop-fix/inner/.git/HEAD', 100)
      ..file('/h/code/shop-fix/inner/x', 1 * gb);
    final items = await recogniseOn(d, run: TreeGit({'/h/code/shop-fix': ('fix', '# x')}));
    final w = items.byRule('git.worktree');
    expect([w.actions, w.refusal], [isEmpty, 'another project lies in it']);
  });
}
