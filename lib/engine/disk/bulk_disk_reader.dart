import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'disk_reader.dart';
import 'entry.dart';

typedef _OpenC = Int32 Function(Pointer<Uint8>, Int32, VarArgs<(Int32,)>);
typedef _OpenD = int Function(Pointer<Uint8>, int, int);
typedef _CloseC = Int32 Function(Int32);
typedef _CloseD = int Function(int);
typedef _FcntlC = Int32 Function(Int32, Int32, VarArgs<(Pointer<Uint8>,)>);
typedef _FcntlD = int Function(int, int, Pointer<Uint8>);
typedef _BulkC = Int32 Function(Int32, Pointer<Uint32>, Pointer<Uint8>, Size, Uint64);
typedef _BulkD = int Function(int, Pointer<Uint32>, Pointer<Uint8>, int, int);
typedef _OneC = Int32 Function(Pointer<Uint8>, Pointer<Uint32>, Pointer<Uint8>, Size, Uint32);
typedef _OneD = int Function(Pointer<Uint8>, Pointer<Uint32>, Pointer<Uint8>, int, int);

/// Reads folders with `getattrlistbulk`: many entries, with allocated sizes, per call.
/// Holds native buffers for its whole life, so make one per isolate and keep it.
class BulkDiskReader implements DiskReader, Finalizable {
  BulkDiskReader() {
    _attributes(_bulkAttrs, withError: true);
    _attributes(_oneAttrs, withError: false);
    // Also runs when the isolate that made this reader ends.
    for (final p in [_bulkAttrs, _oneAttrs, _path, _buffer]) {
      _free.attach(this, p.cast());
    }
  }

  static final _free = NativeFinalizer(malloc.nativeFree);
  static final _lib = DynamicLibrary.process();
  static final _open = _lib.lookupFunction<_OpenC, _OpenD>('open');
  static final _close = _lib.lookupFunction<_CloseC, _CloseD>('close');
  static final _fcntl = _lib.lookupFunction<_FcntlC, _FcntlD>('fcntl');
  static final _bulk = _lib.lookupFunction<_BulkC, _BulkD>('getattrlistbulk');
  static final _one = _lib.lookupFunction<_OneC, _OneD>('getattrlist');

  static const _bufferSize = 256 * 1024;
  static const _pathSize = 4096;

  // O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC
  static const _openFlags = 0x100 | 0x100000 | 0x1000000;

  // O_EVTONLY | O_NONBLOCK | O_CLOEXEC
  static const _watchFlags = 0x8000 | 0x4 | 0x1000000;
  static const _getPath = 50; // F_GETPATH
  static const _noFollow = 0x1;

  static const _returned = 0x80000000;
  static const _error = 0x20000000;
  static const _name = 0x1;
  static const _device = 0x2;
  static const _type = 0x8;
  static const _modified = 0x400;
  static const _opened = 0x1000;
  static const _owner = 0x8000;
  static const _flags = 0x40000;
  static const _fileId = 0x2000000;

  static const _mountStatus = 0x4; // of a folder

  static const _linkCount = 0x1;
  static const _totalSize = 0x2;
  static const _allocSize = 0x4;

  static const _dataless = 0x40000000; // SF_DATALESS

  final Pointer<Uint32> _bulkAttrs = malloc<Uint32>(6);
  final Pointer<Uint32> _oneAttrs = malloc<Uint32>(6);
  final Pointer<Uint8> _path = malloc<Uint8>(_pathSize);
  final Pointer<Uint8> _buffer = malloc<Uint8>(_bufferSize);
  late final Uint8List _bytes = _buffer.asTypedList(_bufferSize);
  late final ByteData _data = ByteData.sublistView(_bytes);

  static void _attributes(Pointer<Uint32> list, {required bool withError}) {
    list[0] = 5; // ATTR_BIT_MAP_COUNT
    list[1] =
        _returned |
        (withError ? _error : 0) |
        _name |
        _device |
        _type |
        _modified |
        _opened |
        _owner |
        _flags |
        _fileId;
    list[2] = 0;
    list[3] = withError ? _mountStatus : 0;
    list[4] = _linkCount | _totalSize | _allocSize;
    list[5] = 0;
  }

  bool _setPath(String path) {
    final bytes = utf8.encode(path);
    if (bytes.length >= _pathSize || bytes.contains(0)) return false;
    _path.asTypedList(_pathSize).setAll(0, bytes);
    _path[bytes.length] = 0;
    return true;
  }

  @override
  DirListing list(String dir) {
    if (!_setPath(dir)) return const DirListing.unreadable();
    final fd = _open(_path, _openFlags, 0);
    if (fd < 0) return const DirListing.unreadable();
    try {
      final entries = <DiskEntry>[];
      _mounted.clear();
      while (true) {
        final n = _bulk(fd, _bulkAttrs, _buffer, _bufferSize, 0);
        if (n == 0) return DirListing(_withMounts(dir, entries));
        if (n < 0) {
          // Some file systems do not support the call: ask entry by entry.
          return entries.isEmpty ? _listSlowly(dir) : DirListing(entries, readable: false);
        }
        var offset = 0;
        for (var i = 0; i < n; i++) {
          final entry = _parse(offset);
          if (entry != null) entries.add(entry);
          offset += _data.getUint32(offset, Endian.little);
        }
      }
    } finally {
      _close(fd);
    }
  }

  /// Names in the last listing where another disk is mounted. The call gives them the device
  /// of the folder they are in, as if they belonged to it.
  final _mounted = <String>{};

  List<DiskEntry> _withMounts(String dir, List<DiskEntry> entries) {
    if (_mounted.isEmpty) return entries;
    return [
      for (final e in entries)
        _mounted.contains(e.name) ? stat('$dir/${e.name}') ?? e.onDevice(-1) : e,
    ];
  }

  DirListing _listSlowly(String dir) {
    try {
      final entries = <DiskEntry>[];
      for (final e in Directory(dir).listSync(followLinks: false)) {
        final s = stat(e.path);
        if (s != null) entries.add(s);
      }
      return DirListing(entries);
    } on FileSystemException {
      return const DirListing.unreadable();
    }
  }

  @override
  DiskEntry? stat(String path) {
    if (!_setPath(path)) return null;
    if (_one(_path, _oneAttrs, _buffer, _bufferSize, _noFollow) != 0) return null;
    return _parse(0);
  }

  @override
  String? realPath(String path) {
    if (!_setPath(path)) return null;
    final fd = _open(_path, _watchFlags, 0);
    if (fd >= 0) {
      try {
        if (_fcntl(fd, _getPath, _buffer) == 0) {
          return utf8.decode(
            Uint8List.sublistView(_bytes, 0, _bytes.indexOf(0)),
            allowMalformed: true,
          );
        }
      } finally {
        _close(fd);
      }
    }
    // It may not be opened.
    try {
      return Directory(path).resolveSymbolicLinksSync();
    } on FileSystemException {
      return null;
    }
  }

  /// One entry: u32 length, the returned attribute set, then each returned attribute,
  /// packed in the order of its bit.
  DiskEntry? _parse(int start) {
    const e = Endian.little;
    var q = start + 4;
    final common = _data.getUint32(q, e);
    final folder = _data.getUint32(q + 8, e);
    final file = _data.getUint32(q + 12, e);
    q += 20;
    if (common & _error != 0) q += 4;
    if (common & _name == 0) return null;
    final nameStart = q + _data.getInt32(q, e);
    final nameLength = _data.getUint32(q + 4, e);
    final name = utf8.decode(
      Uint8List.sublistView(_bytes, nameStart, nameStart + nameLength - 1),
      allowMalformed: true,
    );
    q += 8;

    var device = 0, type = 0, owner = 0, flags = 0, inode = 0, micros = 0;
    DateTime? opened;
    if (common & _device != 0) {
      device = _data.getInt32(q, e);
      q += 4;
    }
    if (common & _type != 0) {
      type = _data.getUint32(q, e);
      q += 4;
    }
    if (common & _modified != 0) {
      micros = _data.getInt64(q, e) * 1000000 + _data.getInt64(q + 8, e) ~/ 1000;
      q += 16;
    }
    if (common & _opened != 0) {
      final at = _data.getInt64(q, e) * 1000000 + _data.getInt64(q + 8, e) ~/ 1000;
      opened = DateTime.fromMicrosecondsSinceEpoch(at);
      q += 16;
    }
    if (common & _owner != 0) {
      owner = _data.getUint32(q, e);
      q += 4;
    }
    if (common & _flags != 0) {
      flags = _data.getUint32(q, e);
      q += 4;
    }
    if (common & _fileId != 0) {
      inode = _data.getUint64(q, e);
      q += 8;
    }

    if (folder & _mountStatus != 0) {
      if (_data.getUint32(q, e) != 0) _mounted.add(name);
      q += 4;
    }

    var links = 1, logical = 0, allocated = 0;
    if (file & _linkCount != 0) {
      links = _data.getUint32(q, e);
      q += 4;
    }
    if (file & _totalSize != 0) {
      logical = _data.getInt64(q, e);
      q += 8;
    }
    if (file & _allocSize != 0) allocated = _data.getInt64(q, e);

    return DiskEntry(
      name: name,
      type: switch (type) {
        1 => EntryType.file,
        2 => EntryType.dir,
        5 => EntryType.link,
        _ => EntryType.other,
      },
      allocated: allocated,
      logical: logical,
      modified: DateTime.fromMicrosecondsSinceEpoch(micros),
      inode: inode,
      linkCount: links,
      device: device,
      owner: owner,
      dataless: flags & _dataless != 0,
      opened: opened,
    );
  }
}
