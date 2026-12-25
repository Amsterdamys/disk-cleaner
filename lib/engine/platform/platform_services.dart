import '../evidence/usage.dart';

class VolumeFacts {
  const VolumeFacts({required this.total, required this.free, this.purgeable = 0});

  /// [free] is free right now. [purgeable] is what macOS can free by itself on top.
  final int total, free, purgeable;
  int get used => total - free;
}

class TrashResult {
  const TrashResult.moved(String this.location) : error = null;
  const TrashResult.failed(String this.error) : location = null;

  /// Where it is now.
  final String? location;
  final String? error;
}

/// What only macOS itself can do.
abstract interface class PlatformServices {
  Future<TrashResult> trash(String path);

  /// Moves a trashed thing back. Returns what went wrong, or null.
  Future<String?> restore(String trashed, String original);
  Future<VolumeFacts> volumeFacts(String path);
  Future<List<RunningApp>> runningApps();
  Future<bool> fullDiskAccess();
  Future<void> openFullDiskAccessSettings();
  Future<void> reveal(String path);

  /// Lets the person pick a folder; null when they changed their mind.
  Future<String?> chooseFolder();
}
