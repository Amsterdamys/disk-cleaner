import 'dart:io';

import 'package:disk_cleaner/engine/execute/remover.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/temp.dart';

void main() {
  test('removes a link, never what it points to', () {
    final d = tempDir().path;
    writeBytes('$d/outside/keep', 10);
    writeBytes('$d/x/f', 10);
    Link('$d/x/l').createSync('$d/outside');
    Link('$d/top').createSync('$d/outside');
    expect(removeTree('$d/x').failed, isEmpty);
    expect(removeTree('$d/top').failed, isEmpty);
    expect(Directory('$d/x').existsSync(), isFalse);
    expect(Link('$d/top').existsSync(), isFalse);
    expect(File('$d/outside/keep').existsSync(), isTrue);
  });

  test('removes read-only folders and files, as in the Go module cache', () {
    final d = tempDir().path;
    writeBytes('$d/mod/a/b/f', 10);
    Process.runSync('/bin/chmod', ['-R', 'a-w', '$d/mod']);
    Process.runSync('/bin/chmod', ['000', '$d/mod/a/b']);
    final r = removeTree('$d/mod');
    expect(r.failed, isEmpty);
    expect(Directory('$d/mod').existsSync(), isFalse);
  });

  test('sockets and pipes too', () {
    final d = tempDir().path;
    Directory('$d/x').createSync();
    Process.runSync('/usr/bin/mkfifo', ['$d/x/pipe']);
    expect(removeTree('$d/x').failed, isEmpty);
    expect(Directory('$d/x').existsSync(), isFalse);
  });

  test('keeps what it is told to keep, also deeper', () {
    final d = tempDir().path;
    for (final f in ['a/x', 'a/LocalHistory/h', 'LocalHistory/h', 'b/y']) {
      writeBytes('$d/c/$f', 10);
    }
    expect(removeTree('$d/c', contentsOnly: true, keep: ['LocalHistory']).failed, isEmpty);
    final left = Directory('$d/c').listSync(recursive: true).whereType<File>().map((f) => f.path);
    expect(left, unorderedEquals(['$d/c/a/LocalHistory/h', '$d/c/LocalHistory/h']));
  });

  test('contents only leaves the folder', () {
    final d = tempDir().path;
    writeBytes('$d/c/a/x', 10);
    final r = removeTree('$d/c', contentsOnly: true);
    expect(Directory('$d/c').listSync(), isEmpty);
    expect(r.removed, 2);
  });

  test('one thing that cannot go does not stop the rest', () {
    final d = tempDir().path;
    writeBytes('$d/c/a/locked', 10);
    writeBytes('$d/c/b/y', 10);
    Process.runSync('/usr/bin/chflags', ['uchg', '$d/c/a/locked']);
    addTearDown(() => Process.runSync('/usr/bin/chflags', ['nouchg', '$d/c/a/locked']));
    final r = removeTree('$d/c');
    expect(r.failed, ['$d/c/a/locked']);
    expect(File('$d/c/b/y').existsSync(), isFalse);
  });

  test('a file, and nothing at all', () {
    final d = tempDir().path;
    writeBytes('$d/f', 10);
    expect(removeTree('$d/f').removed, 1);
    expect(removeTree('$d/f').failed, isEmpty);
  });
}
