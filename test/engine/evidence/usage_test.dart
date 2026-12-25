import 'package:disk_cleaner/engine/evidence/usage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const apps = [RunningApp('com.example.editor', 'Editor'), RunningApp('', 'Tool')];

  test('knows an owner by bundle id, by a part of it, and by name', () {
    expect(runningOwner('com.example.editor', apps)?.name, 'Editor');
    expect(runningOwner('com.example.editor.helper', apps)?.name, 'Editor');
    expect(runningOwner('com.example.editor2', apps), isNull);
    expect(runningOwner('editor', apps)?.name, 'Editor');
    expect(runningOwner('com.apple.other', apps), isNull);
    expect(runningOwner('.x', apps), isNull);
  });
}
