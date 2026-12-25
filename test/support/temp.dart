import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A temporary folder, removed after the test. Its path has no links in it.
Directory tempDir() {
  final made = Directory.systemTemp.createTempSync('disk_cleaner_test_');
  final dir = Directory(made.resolveSymbolicLinksSync());
  addTearDown(() {
    if (!dir.existsSync()) return;
    Process.runSync('/bin/chmod', ['-R', 'u+rwx', dir.path]);
    dir.deleteSync(recursive: true);
  });
  return dir;
}

File writeBytes(String path, int bytes) {
  final f = File(path)..parent.createSync(recursive: true);
  f.writeAsBytesSync(List.filled(bytes, 7));
  return f;
}
