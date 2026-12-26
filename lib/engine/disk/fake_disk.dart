import 'package:path/path.dart' as p;

import 'disk_reader.dart';
import 'entry.dart';

/// A disk in memory, for tests.
class FakeDisk implements DiskReader {
  FakeDisk() {
    _entries['/'] = _make('/', EntryType.dir);
    _children['/'] = {};
  }

  static final _defaultTime = DateTime(2026);

  final _entries = <String, DiskEntry>{};
  final _children = <String, Set<String>>{};
  final _closed = <String>{};
  var _nextInode = 1000000;

  DiskEntry _make(
    String path,
    EntryType type, {
    int bytes = 0,
    DateTime? modified,
    DateTime? opened,
    int? inode,
    int links = 1,
    int device = 1,
    int owner = 501,
  }) => DiskEntry(
    name: p.basename(path),
    type: type,
    allocated: bytes,
    logical: bytes,
    modified: modified ?? _defaultTime,
    inode: inode ?? _nextInode++,
    linkCount: links,
    device: device,
    owner: owner,
    opened: opened,
  );

  void _put(String path, DiskEntry entry) {
    final parent = p.dirname(path);
    if (!_children.containsKey(parent)) dir(parent, device: entry.device);
    _entries[path] = entry;
    _children[parent]!.add(path);
  }

  void dir(String path, {DateTime? modified, bool readable = true, int? device, int owner = 501}) {
    final d = device ?? _entries[p.dirname(path)]?.device ?? 1;
    _put(path, _make(path, EntryType.dir, modified: modified, device: d, owner: owner));
    _children.putIfAbsent(path, () => {});
    readable ? _closed.remove(path) : _closed.add(path);
  }

  /// Files given the same [inode] are hard links of each other.
  void file(
    String path,
    int bytes, {
    DateTime? modified,
    DateTime? opened,
    int? inode,
    int owner = 501,
  }) {
    final device = _entries[p.dirname(path)]?.device ?? 1;
    _put(
      path,
      _make(
        path,
        EntryType.file,
        bytes: bytes,
        modified: modified,
        opened: opened,
        inode: inode,
        links: inode == null ? 1 : 2,
        device: device,
        owner: owner,
      ),
    );
  }

  void link(String path, String target) => _put(path, _make(path, EntryType.link));

  void remove(String path) {
    for (final c in [...?_children[path]]) {
      remove(c);
    }
    _children.remove(path);
    _entries.remove(path);
    _children[p.dirname(path)]?.remove(path);
  }

  @override
  DirListing list(String dir) {
    final children = _children[dir];
    if (children == null || _closed.contains(dir)) return const DirListing.unreadable();
    return DirListing([for (final c in children) _entries[c]!]);
  }

  @override
  DiskEntry? stat(String path) => _entries[path];

  /// Other ways to write a path.
  final realPaths = <String, String>{};

  @override
  String? realPath(String path) => realPaths[path] ?? (_entries.containsKey(path) ? path : null);
}
