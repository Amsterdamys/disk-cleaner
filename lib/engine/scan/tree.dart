/// The folder tree of one scan, kept in memory.
library;

/// A file of at least 1 MB.
class BigFile {
  BigFile(this.name, this.bytes, this.modified, this.opened);
  final String name;
  final int bytes;
  final DateTime modified;

  /// When it was last read, if that is known.
  final DateTime? opened;
}

/// A file with more than one name. It is counted at the first of them.
class HardLink {
  HardLink(this.name, this.device, this.inode, this.bytes, this.modified, this.opened);
  final String name;
  final int device, inode, bytes;
  final DateTime modified;
  final DateTime? opened;
}

class DirNode {
  DirNode(this.name, {this.parent, required this.modified}) : newest = modified;

  /// The full path for a root, else one segment.
  final String name;
  DirNode? parent;
  List<DirNode> children = [];

  /// Allocated bytes of the whole subtree; set when the scan ends.
  int bytes = 0;
  int fileCount = 0;

  /// Like [bytes], with every name of a hard-linked file counted: what a fresh look at this
  /// folder alone can find at most.
  int measured = 0;

  final DateTime modified;

  /// The newest change anywhere in the subtree.
  DateTime newest;
  bool readable = true;

  /// A `.git` here or anywhere below.
  bool repoBelow = false;
  Set<String> markers = {};
  List<BigFile> bigFiles = [];

  /// Bytes of files directly here and of small subtrees folded into this one.
  int own = 0;

  /// Unresolved hard links; empty once the scan has ended.
  List<HardLink> links = [];

  String get path {
    final parts = <String>[];
    DirNode? n = this;
    while (n != null) {
      parts.add(n.name);
      n = n.parent;
    }
    return parts.reversed.join('/');
  }

  DirNode? child(String name) {
    for (final c in children) {
      if (c.name == name) return c;
    }
    return null;
  }

  bool isInside(DirNode other) {
    DirNode? n = this;
    while (n != null) {
      if (identical(n, other)) return true;
      n = n.parent;
    }
    return false;
  }
}

class ScanResult {
  ScanResult({
    required this.started,
    required this.finished,
    required this.roots,
    required this.unreadable,
  });

  final DateTime started, finished;
  final List<DirNode> roots;
  final List<String> unreadable;

  /// The folder at [path]; null when it was not scanned or was too small to keep.
  DirNode? find(String path) {
    for (final r in roots) {
      if (path == r.name) return r;
      if (!path.startsWith('${r.name}/')) continue;
      DirNode? n = r;
      for (final part in path.substring(r.name.length + 1).split('/')) {
        n = n?.child(part);
      }
      return n;
    }
    return null;
  }
}
