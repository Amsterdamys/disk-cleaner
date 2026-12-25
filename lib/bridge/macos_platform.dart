import 'package:flutter/services.dart';

import '../engine/evidence/usage.dart';
import '../engine/platform/platform_services.dart';

/// The Dart side of `macos/Runner/PlatformChannel.swift`.
class MacosPlatform implements PlatformServices {
  const MacosPlatform();

  static const _channel = MethodChannel('disk_cleaner/platform');

  @override
  Future<TrashResult> trash(String path) async {
    try {
      return TrashResult.moved((await _channel.invokeMethod<String>('trash', {'path': path}))!);
    } on PlatformException catch (e) {
      return TrashResult.failed(e.message ?? e.code);
    }
  }

  @override
  Future<String?> restore(String trashed, String original) async {
    try {
      await _channel.invokeMethod<void>('restore', {'trashed': trashed, 'original': original});
      return null;
    } on PlatformException catch (e) {
      return e.message ?? e.code;
    }
  }

  @override
  Future<VolumeFacts> volumeFacts(String path) async {
    final m = (await _channel.invokeMapMethod<String, int>('volumeFacts', {'path': path}))!;
    return VolumeFacts(total: m['total']!, free: m['free']!, purgeable: m['purgeable']!);
  }

  @override
  Future<List<RunningApp>> runningApps() async => [
    for (final a in (await _channel.invokeListMethod<Map<Object?, Object?>>('runningApps'))!)
      RunningApp(a['id'] as String? ?? '', a['name'] as String? ?? ''),
  ];

  @override
  Future<bool> fullDiskAccess() async => (await _channel.invokeMethod<bool>('fullDiskAccess'))!;

  @override
  Future<void> openFullDiskAccessSettings() =>
      _channel.invokeMethod<void>('openFullDiskAccessSettings');

  @override
  Future<void> reveal(String path) => _channel.invokeMethod<void>('reveal', {'path': path});

  @override
  Future<String?> chooseFolder() => _channel.invokeMethod<String>('chooseFolder');
}
