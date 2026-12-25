import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('engine imports no Flutter, app or bridge code', () {
    final bad = RegExp(
      r'''import\s+['"](package:flutter/|dart:ui|.*(/app/|/bridge/))''',
    );
    final files = Directory('lib/engine')
        .listSync(recursive: true)
        .whereType<File>()
        .toList();
    expect(files, isNotEmpty);
    for (final f in files) {
      expect(bad.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
    }
  });
}
