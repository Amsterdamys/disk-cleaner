import 'dart:io';

import 'package:disk_cleaner/engine/evidence/worktrees.dart';
import 'package:disk_cleaner/engine/platform/process_runner.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/git.dart';
import '../../support/temp.dart';

void main() {
  final run = SystemProcessRunner();
  late String repo, tree;

  setUp(() {
    repo = pushedRepo(tempDir().path);
    tree = '$repo-fix';
    git(repo, ['worktree', 'add', '-q', '-b', 'fix', tree]);
  });

  Future<WorktreeState> state() async =>
      worktreeState(run, repo, (await linkedWorktrees(run, repo)).single);

  test('lists the extra copies, not the project itself', () async {
    final w = (await linkedWorktrees(run, repo)).single;
    expect([w.path, w.branch, w.locked], [tree, 'fix', null]);
    expect((await linkedWorktrees(run, tree)).single.path, tree, reason: 'asked from the copy');
    Directory(tree).renameSync('$tree-moved');
    expect(await linkedWorktrees(run, repo), isEmpty, reason: 'nothing is there any more');
  });

  test('a clean copy can go: its branch stays in the project', () async {
    File('$tree/a.txt').writeAsStringSync('more\n');
    git(tree, ['add', '.']);
    git(tree, ['commit', '-qm', 'not pushed']);
    final s = await state();
    expect([s.refusal, s.own], [null, isEmpty]);
  });

  test('a stash or a branch of the project does not hold it back', () async {
    File('$repo/a.txt').writeAsStringSync('stashed\n');
    git(repo, ['stash']);
    git(repo, ['branch', 'local-only']);
    expect((await state()).refusal, isNull);
  });

  test('changes that are not committed hold it back', () async {
    File('$tree/a.txt').writeAsStringSync('changed\n');
    expect((await state()).refusal, '1 change in it is not committed');
    File('$tree/new.txt').writeAsStringSync('x');
    expect((await state()).refusal, '2 changes in it are not committed');
  });

  test('commits on no branch hold it back', () async {
    git(tree, ['checkout', '-q', '--detach']);
    expect((await state()).refusal, isNull, reason: 'the commit is on a branch too');
    File('$tree/a.txt').writeAsStringSync('loose\n');
    git(tree, ['commit', '-qam', 'loose']);
    expect((await state()).refusal, 'commits in it are on no branch');
  });

  test('a lock holds it back', () async {
    git(repo, ['worktree', 'lock', '--reason', 'on a trip', tree]);
    expect((await state()).refusal, 'it is locked in git: on a trip');
  });

  test('submodules hold it back: git does not remove such a copy', () async {
    File('$tree/.gitmodules').writeAsStringSync('');
    git(tree, ['add', '-f', '.gitmodules']);
    git(tree, ['commit', '-qm', 'sub']);
    expect((await state()).refusal, 'it holds other repositories (submodules)');
  });

  test('ignored files that exist only there are named', () async {
    File('$repo/.git/info/exclude').writeAsStringSync('.env\nnotes.md\nnode_modules/\n*.log\n');
    for (final f in ['.env', 'notes.md', 'node_modules/x', 'run.log']) {
      writeBytes('$tree/$f', 10);
    }
    expect((await state()).own, ['.env', 'notes.md']);
    writeBytes('$repo/.env', 10);
    expect((await state()).own, ['notes.md'], reason: 'the project has the same file');
    writeBytes('$repo/.env', 11);
    expect((await state()).own, ['.env', 'notes.md'], reason: 'it differs');
  });

  test('finished: merged, or its branch is gone from the server', () async {
    expect((await state()).finished, contains('main branch'));
    File('$tree/a.txt').writeAsStringSync('more\n');
    git(tree, ['commit', '-qam', 'work']);
    expect((await state()).finished, isNull);
    git(tree, ['push', '-q', '-u', 'origin', 'fix']);
    expect((await state()).finished, isNull);
    git(repo, ['push', '-q', 'origin', '--delete', 'fix']);
    expect((await state()).finished, contains('deleted on the server'));
  });

  test('when git cannot answer it stays', () async {
    final w = (await linkedWorktrees(run, repo)).single;
    final s = await worktreeState(FakeProcessRunner(), repo, w);
    expect(s.refusal, 'its git state could not be checked');
    expect(await linkedWorktrees(FakeProcessRunner(), repo), isEmpty);
  });
}
