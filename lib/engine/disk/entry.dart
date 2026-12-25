/// One thing inside a folder, as the file system reports it.
library;

enum EntryType { file, dir, link, other }

class DiskEntry {
  const DiskEntry({
    required this.name,
    required this.type,
    required this.allocated,
    required this.logical,
    required this.modified,
    required this.inode,
    required this.linkCount,
    required this.device,
    required this.owner,
    this.dataless = false,
  });

  final String name;
  final EntryType type;

  /// Bytes the entry takes on the disk; [logical] is its length.
  final int allocated, logical;
  final DateTime modified;
  final int inode, linkCount, device, owner;

  /// A placeholder for content that lives in the cloud.
  final bool dataless;

  DiskEntry onDevice(int device) => DiskEntry(
    name: name,
    type: type,
    allocated: allocated,
    logical: logical,
    modified: modified,
    inode: inode,
    linkCount: linkCount,
    device: device,
    owner: owner,
    dataless: dataless,
  );
}

class DirListing {
  const DirListing(this.entries, {this.readable = true});
  const DirListing.unreadable() : entries = const [], readable = false;

  final List<DiskEntry> entries;
  final bool readable;
}
