import 'disk_reader.dart';
import 'entry.dart';

/// Allocated bytes of [path] and everything in it, on its own volume, hard links once.
int sizeOf(DiskReader disk, String path) => measureTree(disk, path).bytes;

/// The same, with the time of the newest file in it, and whether another disk is mounted in it.
({int bytes, DateTime? newest, bool mounted}) measureTree(DiskReader disk, String path) {
  final top = disk.stat(path);
  if (top == null) return (bytes: 0, newest: null, mounted: false);
  if (top.type != EntryType.dir)
    return (bytes: top.allocated, newest: top.modified, mounted: false);
  final seen = <int>{};
  final stack = [path];
  var total = 0;
  var mounted = false;
  DateTime? newest;
  while (stack.isNotEmpty) {
    final dir = stack.removeLast();
    for (final e in disk.list(dir).entries) {
      if (e.device != top.device) {
        mounted = true;
        continue;
      }
      if (e.type == EntryType.dir) {
        stack.add('$dir/${e.name}');
        continue;
      }
      if (newest == null || e.modified.isAfter(newest)) newest = e.modified;
      if (e.linkCount < 2 || seen.add(e.inode)) total += e.allocated;
    }
  }
  return (bytes: total, newest: newest, mounted: mounted);
}
