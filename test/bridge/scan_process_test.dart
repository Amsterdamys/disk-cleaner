import 'dart:io';

import 'package:disk_cleaner/bridge/scan_process.dart';
import 'package:disk_cleaner/engine/platform/platform_services.dart';
import 'package:disk_cleaner/engine/scan/scanner.dart';
import 'package:disk_cleaner/engine/store/store.dart';
import 'package:disk_cleaner/engine/wire.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/recognise.dart';
import '../support/temp.dart';

void main() {
  final request = ScanRequest(
    paths: userPaths,
    settings: const Settings(),
    volume: const VolumeFacts(total: 9, free: 8),
    apps: const [],
    ruleTexts: const {},
    appData: '/h/data',
    now: now,
  );

  /// Runs a shell script in place of the app.
  Future<Object?> outcome(String script, {CancelToken? cancel}) async {
    final file = File('${tempDir().path}/app')..writeAsStringSync('#!/bin/sh\n$script\n');
    Process.runSync('/bin/chmod', ['+x', file.path]);
    try {
      return await ScanProcess(
        executable: file.path,
        startLimit: const Duration(milliseconds: 700),
      ).run(request, onProgress: (_) {}, cancel: cancel ?? CancelToken());
    } on Object catch (e) {
      return e;
    }
  }

  test('one that never starts is given up, and said', () async {
    expect('${await outcome('echo note; sleep 30')}', contains('did not start'));
  });

  test('one that ends early is said, with its last words', () async {
    expect('${await outcome('echo "@scan h"; echo no room >&2; exit 3')}', contains('no room'));
  });

  test('what goes wrong in it arrives', () async {
    expect('${await outcome('echo "@scan h"; echo \'@scan f"broken"\'')}', contains('broken'));
  });

  test('cancel ends it at once', () async {
    final cancel = CancelToken();
    final watch = Stopwatch()..start();
    final result = outcome('echo "@scan h"; sleep 30', cancel: cancel);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    cancel.cancel();
    expect(await result, isA<ScanCancelled>());
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
  });
}
