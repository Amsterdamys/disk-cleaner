import 'dart:io';

import 'package:disk_cleaner/engine/evidence/open_files.dart';
import 'package:disk_cleaner/engine/platform/process_runner.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/temp.dart';

void main() {
  FakeProcessRunner fake(String lsof, {String comm = '', String args = ''}) => FakeProcessRunner()
    ..on('lsof', OpenFiles.lsofArgs, RunResult(stdout: lsof, exitCode: 1))
    ..on('ps', OpenFiles.commArgs, RunResult(stdout: comm))
    ..on('ps', OpenFiles.argsArgs, RunResult(stdout: args));

  test('a file open deep inside holds the folder', () async {
    final o = await OpenFiles.snapshot(
      fake('p12\ncpostgres\nfcwd\nn/\nf3\nn/a/b/c.db\np13\ncnode\nn/x/y\n'),
    );
    expect(o.complete, isTrue, reason: 'lsof ends with 1 whenever it could not see something');
    expect(o.holderOf('/a'), 'postgres');
    expect(o.holderOf('/a/b/c.db'), 'postgres');
    expect(o.holderOf('/A/B'), 'postgres', reason: 'letter case does not matter on this disk');
    expect(o.holderOf('/x'), 'node');
    expect(o.holderOf('/b'), isNull);
  });

  test('/a/bc open does not hold /a/b, nor does a folder above', () async {
    final o = await OpenFiles.snapshot(fake('p1\ncx\nn/a/bc\nn/a/b-1\nn/a\n'));
    expect(o.holderOf('/a/b'), isNull);
  });

  test('lsof missing or cut short: complete is false', () async {
    expect((await OpenFiles.snapshot(FakeProcessRunner())).complete, isFalse);
    final cut = FakeProcessRunner()
      ..on('lsof', OpenFiles.lsofArgs, const RunResult(stdout: 'p1\ncx\nn/a\n', timedOut: true));
    expect((await OpenFiles.snapshot(cut)).complete, isFalse);
  });

  test('finds a process by name and argument', () async {
    final o = await OpenFiles.snapshot(
      fake(
        'p1\ncx\nn/a\n',
        comm: '  77 /opt/my sdk/qemu-system-aarch64\n  78 /bin/zsh\n',
        args: '  77 /opt/my sdk/qemu-system-aarch64 -avd phone\n  78 zsh tablet\n',
      ),
    );
    expect(o.processMatches('qemu-system-*', 'phone'), isTrue);
    expect(o.processMatches('qemu-system-*', 'tablet'), isFalse);
    expect(o.processMatches('qemu-system-*', null), isTrue);
    expect(o.processMatches('qemu', null), isFalse);
  });

  test('the real lsof: odd names are found', () async {
    final dir = tempDir();
    final names = ['emoji 🎬', 'line\nbreak', r'back\slash', 'e\u0301cole', 'tab\there', r'x\x41'];
    final children = <Process>[];
    addTearDown(() {
      for (final c in children) {
        c.kill();
      }
    });
    for (final (i, n) in names.indexed) {
      final f = writeBytes('${dir.path}/$i/$n', 10);
      children.add(await Process.start('/usr/bin/tail', ['-f', f.path]));
    }
    writeBytes('${dir.path}/closed/x', 10);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final o = await OpenFiles.snapshot(SystemProcessRunner());
    expect(o.complete, isTrue);
    for (final (i, n) in names.indexed) {
      expect(o.holderOf('${dir.path}/$i'), 'tail', reason: n);
      expect(o.holderOf('${dir.path}/$i/$n'), 'tail', reason: n);
    }
    expect(o.holderOf('${dir.path}/closed'), isNull);
    expect(o.processMatches('tail', '${dir.path}/0'), isTrue);
  });
}
