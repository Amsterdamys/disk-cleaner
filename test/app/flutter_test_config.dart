import 'dart:async';
import 'dart:io';

import 'package:disk_cleaner/app/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Measures and draws text with the font the app has on a Mac, not with test squares.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final system = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
  await (FontLoader(fontFamily)..addFont(Future.value(ByteData.sublistView(system)))).load();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  await testMain();
}
