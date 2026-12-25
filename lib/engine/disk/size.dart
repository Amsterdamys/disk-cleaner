import 'disk_reader.dart';
import 'entry.dart';

/// Allocated bytes of [path] and everything in it, on its own volume, hard links once.
int sizeOf(DiskReader disk, String path) {
  final top = disk.stat(path);
  if (top == null) return 0;
  if (top.type != EntryType.dir) return top.allocated;
  final seen = <int>{};
  final stack = [path];
  var total = 0;
  while (stack.isNotEmpty) {
    final dir = stack.removeLast();
    for (final e in disk.list(dir).entries) {
      if (e.device != top.device) continue;
      if (e.type == EntryType.dir) {
        stack.add('$dir/${e.name}');
      } else if (e.linkCount < 2 || seen.add(e.inode)) {
        total += e.allocated;
      }
    }
  }
  return total;
}
