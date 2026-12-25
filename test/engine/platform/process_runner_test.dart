import 'dart:io';

import 'package:disk_cleaner/engine/platform/process_runner.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/temp.dart';

void main() {
  File script(String path, String body) {
    final f = File(path)..writeAsStringSync('#!/bin/sh\n$body\n');
    Process.runSync('/bin/chmod', ['+x', path]);
    return f;
  }

  test('finds a tool outside PATH', () async {
    final dir = tempDir();
    script('${dir.path}/my-tool', r'echo "got $1"');
    final run = SystemProcessRunner(environment: {'PATH': ''}, extraDirs: [dir.path]);
    final r = await run.run('my-tool', ['a b']);
    expect(r.ok, isTrue);
    expect(r.stdout, 'got a b\n');
  });

  test('a missing tool is a result, not an error', () async {
    final r = await SystemProcessRunner().run('no-such-tool-here', []);
    expect(r.missing, isTrue);
    expect(r.ok, isFalse);
  });

  test('a failing tool gives its code and message', () async {
    final r = await SystemProcessRunner().run('sh', ['-c', 'echo no >&2; exit 3']);
    expect([r.exitCode, r.stderr, r.ok], [3, 'no\n', false]);
  });

  test('a slow tool is killed at the limit, with its children', () async {
    final watch = Stopwatch()..start();
    final r = await SystemProcessRunner().run('sh', [
      '-c',
      'sleep 5; echo x',
    ], limit: const Duration(milliseconds: 200));
    expect(r.timedOut, isTrue);
    expect(r.ok, isFalse);
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
  });

  test('passes input and a working folder', () async {
    final dir = tempDir();
    final r = await SystemProcessRunner().run(
      'sh',
      ['-c', 'cat; pwd'],
      input: 'hi\n',
      cwd: dir.path,
    );
    expect(r.stdout, 'hi\n${dir.path}\n');
  });

  test('a working folder that is gone is a failure, not an error', () async {
    expect((await SystemProcessRunner().run('ls', [], cwd: '/nowhere/x')).ok, isFalse);
  });
}
