import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import '../disk/bulk_disk_reader.dart';
import '../disk/disk_reader.dart';
import '../disk/entry.dart';

class RemoveOutcome {
  const RemoveOutcome(this.removed, this.failed);

  /// Files, links and folders that are gone.
  final int removed;
  final List<String> failed;
}

typedef _PathC = Int32 Function(Pointer<Utf8>);
typedef _PathD = int Function(Pointer<Utf8>);
typedef _ModeC = Int32 Function(Pointer<Utf8>, Uint16);
typedef _ModeD = int Function(Pointer<Utf8>, int);

final _lib = DynamicLibrary.process();
final _unlink = _lib.lookupFunction<_PathC, _PathD>('unlink');
final _rmdir = _lib.lookupFunction<_PathC, _PathD>('rmdir');
final _chmod = _lib.lookupFunction<_ModeC, _ModeD>('chmod');

bool _call(String path, int Function(Pointer<Utf8>) f) => using((a) {
  return f(path.toNativeUtf8(allocator: a)) == 0;
});

/// Removes [path] for good, deepest first. A link is removed as a link and never entered;
/// neither is another volume. Names in [keep] stay wherever they are found. A thing that
/// cannot be removed is listed and the rest goes on. Run it in an isolate of its own.
RemoveOutcome removeTree(String path, {bool contentsOnly = false, List<String> keep = const []}) {
  final disk = BulkDiskReader();
  final top = disk.stat(path);
  if (top == null) return const RemoveOutcome(0, []);
  // Another disk mounted here is not ours to empty.
  if (disk.stat(p.dirname(path))?.device != top.device) return RemoveOutcome(0, [path]);
  final remover = _Remover(disk, top.device, keep.toSet());
  if (top.type != EntryType.dir) {
    remover.one(path, _unlink);
  } else {
    remover.folder(path, self: !contentsOnly);
  }
  return RemoveOutcome(remover.removed, remover.failed);
}

class _Remover {
  _Remover(this.disk, this.device, this.keep);
  final DiskReader disk;
  final int device;
  final Set<String> keep;
  int removed = 0;
  final failed = <String>[];

  bool one(String path, int Function(Pointer<Utf8>) f) {
    if (_call(path, f)) {
      removed++;
      return true;
    }
    failed.add(path);
    return false;
  }

  /// Returns whether the folder is empty now (or gone, with [self]).
  bool folder(String path, {required bool self}) {
    var listing = disk.list(path);
    // Our own folders may be read-only; the check for a link was made by the caller.
    if (!listing.readable && disk.stat(path)?.type == EntryType.dir) {
      _call(path, (p) => _chmod(p, 0x1C0));
      listing = disk.list(path);
    }
    if (!listing.readable) {
      failed.add(path);
      return false;
    }
    var empty = true;
    var opened = false;
    for (final e in listing.entries) {
      final at = '$path/${e.name}';
      if (keep.contains(e.name)) {
        empty = false;
        continue;
      }
      if (e.device != device) {
        failed.add(at);
        empty = false;
        continue;
      }
      final isDir = e.type == EntryType.dir;
      if (isDir && !folder(at, self: false)) {
        empty = false;
        continue;
      }
      final f = isDir ? _rmdir : _unlink;
      if (_call(at, f)) {
        removed++;
        continue;
      }
      if (!opened) {
        opened = true;
        _call(path, (p) => _chmod(p, 0x1C0));
      }
      if (!one(at, f)) empty = false;
    }
    if (self && empty) return one(path, _rmdir);
    return empty;
  }
}
