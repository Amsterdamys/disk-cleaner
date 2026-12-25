import '../disk/disk_reader.dart';
import '../disk/entry.dart';

/// What a path was when the plan was made, to notice that it is something else now.
class Fingerprint {
  const Fingerprint({
    required this.type,
    required this.inode,
    required this.device,
    required this.bytes,
    required this.modified,
  });

  final EntryType type;
  final int inode, device;

  /// The length of a file; for a folder the size that was measured.
  final int bytes;
  final DateTime modified;

  /// [bytes] is used for folders only.
  static Fingerprint? of(DiskReader disk, String path, int bytes) {
    final e = disk.stat(path);
    if (e == null) return null;
    return Fingerprint(
      type: e.type,
      inode: e.inode,
      device: e.device,
      bytes: e.type == EntryType.dir ? bytes : e.logical,
      modified: e.modified,
    );
  }

  /// Null when [now] is still the same thing. A folder may change inside, and only
  /// growing by more than a tenth counts: that is new content nobody approved.
  String? changedSince(Fingerprint now) {
    const changed = 'changed since the plan';
    if (now.type != type || now.inode != inode) return changed;
    if (now.device != device) return 'on another disk than when it was scanned';
    if (type == EntryType.dir) return now.bytes * 10 > bytes * 11 ? changed : null;
    return now.bytes != bytes || now.modified != modified ? changed : null;
  }
}
