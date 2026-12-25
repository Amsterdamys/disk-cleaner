import 'dart:io';

import 'package:disk_cleaner/engine/disk/bulk_disk_reader.dart';
import 'package:disk_cleaner/engine/evidence/git_state.dart';
import 'package:disk_cleaner/engine/platform/process_runner.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/git.dart';
import '../../support/temp.dart';

void main() {
  final run = SystemProcessRunner();

  Future<void> expectDirty(String repo, String reason) async {
    final s = await gitState(run, repo);
    expect(s.clean, isFalse);
    expect(s.reason, contains(reason));
  }

  test('committed and pushed is clean', () async {
    final repo = pushedRepo(tempDir().path);
    writeBytes('$repo/ignored/x', 10);
    final s = await gitState(run, repo);
    expect(s.clean, isTrue, reason: s.reason);
  });

  test('a changed file', () async {
    final repo = pushedRepo(tempDir().path);
    File('$repo/a.txt').writeAsStringSync('two\n');
    await expectDirty(repo, 'uncommitted');
  });

  test('a new file', () async {
    final repo = pushedRepo(tempDir().path);
    File('$repo/new.txt').writeAsStringSync('x');
    await expectDirty(repo, 'uncommitted');
  });

  test('a stash', () async {
    final repo = pushedRepo(tempDir().path);
    File('$repo/a.txt').writeAsStringSync('two\n');
    git(repo, ['stash', '-q']);
    await expectDirty(repo, 'stash');
  });

  test('a commit that was not pushed', () async {
    final repo = pushedRepo(tempDir().path);
    git(repo, ['commit', '-q', '--allow-empty', '-m', 'two']);
    await expectDirty(repo, '1 branch not pushed');
  });

  test('branches that were never pushed', () async {
    final repo = pushedRepo(tempDir().path);
    git(repo, ['branch', 'b1']);
    git(repo, ['branch', 'b2']);
    await expectDirty(repo, '2 branches not pushed');
  });

  test('a commit on no branch', () async {
    final repo = pushedRepo(tempDir().path);
    git(repo, ['checkout', '-q', '--detach']);
    git(repo, ['commit', '-q', '--allow-empty', '-m', 'loose']);
    await expectDirty(repo, 'not pushed');
  });

  test('no server copy at all', () async {
    final dir = tempDir().path;
    git(dir, ['init', '-q', 'solo']);
    File('$dir/solo/a').writeAsStringSync('x');
    git('$dir/solo', ['add', '-A']);
    git('$dir/solo', ['commit', '-q', '-m', 'x']);
    await expectDirty('$dir/solo', 'only on this Mac');
  });

  test('a time-out, a missing git or a broken repository is not clean', () async {
    final slow = FakeProcessRunner()
      ..on('git', ['status', '--porcelain=v2', '--branch'], const RunResult(timedOut: true));
    expect((await gitState(slow, '/x')).clean, isFalse);
    expect((await gitState(FakeProcessRunner(), '/x')).clean, isFalse);
    final dir = tempDir();
    Directory('${dir.path}/.git').createSync();
    expect((await gitState(run, dir.path)).clean, isFalse);
  });

  test('finds repositories, nested and bare', () async {
    final dir = tempDir().path;
    final work = pushedRepo(dir);
    git(work, ['init', '-q', 'ignored/deep/er/inner']);
    writeBytes('$dir/plain/x', 10);
    expect(
      await findRepos(BulkDiskReader(), dir),
      unorderedEquals([work, '$dir/server.git', '$work/ignored/deep/er/inner']),
    );
    expect(await findRepos(BulkDiskReader(), '$dir/plain'), isEmpty);
    expect(await findRepos(BulkDiskReader(), '$dir/plain/x'), isEmpty);
  });

  test('says which paths git ignores', () async {
    final repo = pushedRepo(tempDir().path);
    File('$repo/.gitignore').writeAsStringSync('ignored/\nforced/\n');
    writeBytes('$repo/ignored/x', 10);
    writeBytes('$repo/tracked/x', 10);
    writeBytes('$repo/forced/x', 10);
    git(repo, ['add', '-f', 'tracked/x', 'forced/x']);
    final paths = ['$repo/ignored', '$repo/tracked', '$repo/forced'];
    expect(await ignoredByGit(run, repo, paths), {'$repo/ignored'});
    expect(await ignoredByGit(FakeProcessRunner(), repo, paths), isEmpty);
    expect(await ignoredByGit(run, repo, []), isEmpty);
  });
}
