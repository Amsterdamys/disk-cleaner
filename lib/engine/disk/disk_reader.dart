import 'entry.dart';

abstract interface class DiskReader {
  /// Never throws: a folder that cannot be read is `readable: false`.
  DirListing list(String dir);

  /// Null when nothing is there. Describes a link itself, never its target.
  DiskEntry? stat(String path);
}
