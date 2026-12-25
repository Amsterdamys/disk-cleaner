import '../scan/tree.dart';

/// Which bytes of the tree already belong to an item. Claim the deepest things first.
class Claims {
  final _below = Map<DirNode, int>.identity();
  final _folders = Set<DirNode>.identity();
  final _files = Set<BigFile>.identity();
  final paths = <String>{};

  /// The folders of projects.
  final projects = Set<DirNode>.identity();

  /// Run once every claim has been made: for items with several parts.
  final atEnd = <void Function()>[];

  bool hasFolder(DirNode n) => _folders.contains(n);
  bool hasFile(BigFile f) => _files.contains(f);

  /// This folder or one above it belongs to an item.
  bool covers(DirNode n) {
    DirNode? at = n;
    while (at != null) {
      if (_folders.contains(at)) return true;
      at = at.parent;
    }
    return false;
  }

  /// Bytes of [n] that no item has yet.
  int unclaimed(DirNode n) => _folders.contains(n) ? 0 : n.bytes - (_below[n] ?? 0);

  int takeFolder(DirNode n, String path) {
    final bytes = unclaimed(n);
    if (!_folders.add(n)) return 0;
    paths.add(path);
    _addAbove(n, bytes);
    return bytes;
  }

  int takeFile(DirNode folder, BigFile file, String path) {
    if (_folders.contains(folder) || !_files.add(file)) return 0;
    paths.add(path);
    _addAbove(folder, file.bytes);
    return file.bytes;
  }

  void _addAbove(DirNode from, int bytes) {
    DirNode? at = from;
    while (at != null) {
      _below[at] = (_below[at] ?? 0) + bytes;
      at = at.parent;
    }
  }

  /// Claimed paths strictly inside [path].
  Iterable<String> inside(String path) => paths.where((p) => p.startsWith('$path/'));
}
