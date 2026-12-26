import 'dart:async';
import 'dart:isolate';

import '../disk/disk_reader.dart';
import '../disk/entry.dart';
import 'tree.dart';

const markerNames = {
  '.git', 'package.json', 'Cargo.toml', 'pom.xml', 'Podfile', 'pyvenv.cfg', 'pyproject.toml',
  'build.gradle', 'build.gradle.kts', 'pubspec.yaml', 'go.mod', 'composer.json', 'Gemfile',
  'CACHEDIR.TAG', //
};

/// Subtrees smaller than this are counted in their parent and not kept.
const foldBelow = 1000000;

class CancelToken {
  bool _cancelled = false;
  bool get cancelled => _cancelled;
  void cancel() => _cancelled = true;
}

class ScanCancelled implements Exception {}

enum ScanStep { reading, checking }

class ScanProgress {
  const ScanProgress(
    this.folders,
    this.current, {
    this.files = 0,
    this.bytes = 0,
    this.share = 0,
    this.step = ScanStep.reading,
  });

  final int folders, files, bytes;
  final String current;

  /// How much of the whole work is done, 0 to 1.
  final double share;
  final ScanStep step;

  ScanProgress at(double share, [ScanStep? step]) => ScanProgress(
    folders,
    current,
    files: files,
    bytes: bytes,
    share: share,
    step: step ?? this.step,
  );
}

/// What a scan covers, in order (other users' homes are left out in this version).
List<String> scanRoots(String home) => [
  home, '/Applications', '/Library', '/opt', '/usr/local', //
  '/private/tmp', '/private/var', '/Users/Shared', '/cores',
];

/// A folder still to be read. [parent] is null for a root.
class _Job {
  _Job(this.name, this.path, this.device, this.modified, this.parent);
  final String name, path;
  final int device;
  final DateTime modified;
  final DirNode? parent;
}

class _Order {
  _Order(this.id, this.name, this.path, this.device, this.modified);
  final int id;
  final String name, path;
  final int device;
  final DateTime modified;
}

class _Done {
  _Done(this.id, this.node, this.left, this.folders, this.files, this.bytes, this.unreadable);
  final int id;
  final DirNode node;

  /// Folders below [node] that were not read; each parent is inside [node].
  final List<_Job> left;
  final int folders, files, bytes;
  final List<String> unreadable;
}

class Scanner {
  Scanner(this.reader, {this.isolates = 8});

  /// Called once in every worker. Must be sendable to another isolate unless [isolates] is 0.
  final DiskReader Function() reader;

  /// 0 runs everything in the calling isolate, for tests.
  final int isolates;

  Future<ScanResult> scan(
    List<String> roots, {
    void Function(ScanProgress)? onProgress,
    CancelToken? cancel,
  }) async {
    final started = DateTime.now();
    final disk = reader();
    final jobs = <_Job>[];
    for (final path in _outermost(roots)) {
      final e = disk.stat(path);
      if (e == null || e.type != EntryType.dir) continue;
      jobs.add(_Job(path, path, e.device, e.modified, null));
    }
    final order = [for (final j in jobs) j.path];
    final found = <DirNode>[];
    final unreadable = <String>[];
    var folders = 0, files = 0, bytes = 0;
    final sinceReport = Stopwatch()..start();
    var reported = false;

    void accept(_Job job, _Done done, void Function(_Job) enqueue) {
      done.node.parent = job.parent;
      if (job.parent == null) {
        found.add(done.node);
      } else {
        job.parent!.children.add(done.node);
      }
      folders += done.folders;
      files += done.files;
      bytes += done.bytes;
      unreadable.addAll(done.unreadable);
      done.left.forEach(enqueue);
      if (onProgress != null && (!reported || sinceReport.elapsedMilliseconds >= 100)) {
        reported = true;
        sinceReport.reset();
        onProgress(ScanProgress(folders, job.path, files: files, bytes: bytes));
      }
    }

    void checkCancel() {
      if (cancel?.cancelled ?? false) throw ScanCancelled();
    }

    if (isolates == 0) {
      while (jobs.isNotEmpty) {
        checkCancel();
        final job = jobs.removeLast();
        accept(job, _walk(disk, _Order(0, job.name, job.path, job.device, job.modified)), jobs.add);
      }
    } else {
      await _parallel(jobs, accept, checkCancel);
    }
    checkCancel();

    found.sort((a, b) => order.indexOf(a.name).compareTo(order.indexOf(b.name)));
    final seen = <(int, int)>{};
    for (final r in found) {
      _fold(r, const {});
      _finish(r, seen);
    }
    return ScanResult(
      started: started,
      finished: DateTime.now(),
      roots: found,
      unreadable: unreadable..sort(),
    );
  }

  Future<void> _parallel(
    List<_Job> queue,
    void Function(_Job, _Done, void Function(_Job)) accept,
    void Function() checkCancel,
  ) async {
    if (queue.isEmpty) return;
    final inbox = ReceivePort();
    final workers = <Isolate>[];
    final idle = <SendPort>[];
    final running = <int, _Job>{};
    var nextId = 0;

    void handOut() {
      while (idle.isNotEmpty && queue.isNotEmpty) {
        final count = (queue.length / isolates).ceil().clamp(1, 32);
        final batch = <_Order>[];
        for (var i = 0; i < count; i++) {
          final job = queue.removeLast();
          final id = nextId++;
          running[id] = job;
          batch.add(_Order(id, job.name, job.path, job.device, job.modified));
        }
        idle.removeLast().send(batch);
      }
    }

    // Cancel works even while every worker is busy.
    final poll = Timer.periodic(const Duration(milliseconds: 50), (_) => inbox.sendPort.send(null));
    try {
      for (var i = 0; i < isolates; i++) {
        workers.add(
          await Isolate.spawn(_worker, (inbox.sendPort, reader), onError: inbox.sendPort),
        );
      }
      await for (final message in inbox) {
        checkCancel();
        switch (message) {
          case final SendPort ready:
            idle.add(ready);
          case final _Done done:
            accept(running.remove(done.id)!, done, queue.add);
          case [final error, final stack]:
            throw RemoteError('$error', '$stack');
        }
        handOut();
        if (queue.isEmpty && running.isEmpty) break;
      }
    } finally {
      poll.cancel();
      inbox.close();
      for (final w in workers) {
        w.kill(priority: Isolate.immediate);
      }
    }
  }

  static List<String> _outermost(List<String> roots) => [
    for (final r in roots)
      if (!roots.any((o) => r != o && r.startsWith('$o/'))) r,
  ];
}

void _worker((SendPort, DiskReader Function()) start) {
  final (main, reader) = start;
  final disk = reader();
  final inbox = ReceivePort();
  main.send(inbox.sendPort);
  inbox.listen((batch) {
    for (final order in batch as List<_Order>) {
      main.send(_walk(disk, order));
    }
    main.send(inbox.sendPort);
  });
}

const _foldersPerJob = 400;

/// Reads up to [_foldersPerJob] folders, deepest first, and hands back the rest.
_Done _walk(DiskReader disk, _Order order) {
  final root = DirNode(order.name, modified: order.modified);
  final stack = [_Job(order.name, order.path, order.device, order.modified, null)];
  final nodes = <DirNode?>[root];
  final unreadable = <String>[];
  var folders = 0, files = 0, bytes = 0;

  while (stack.isNotEmpty && folders < _foldersPerJob) {
    final job = stack.removeLast();
    var node = nodes.removeLast();
    if (node == null) {
      node = DirNode(job.name, parent: job.parent, modified: job.modified);
      job.parent!.children.add(node);
    }
    folders++;
    final listing = disk.list(job.path);
    if (!listing.readable) {
      node.readable = false;
      unreadable.add(job.path);
    }
    for (final e in listing.entries) {
      _mark(node, e.name);
      if (e.type == EntryType.dir) {
        if (e.device != order.device) continue;
        stack.add(_Job(e.name, '${job.path}/${e.name}', e.device, e.modified, node));
        nodes.add(null);
        continue;
      }
      node.fileCount++;
      files++;
      bytes += e.allocated;
      if (e.modified.isAfter(node.newest)) node.newest = e.modified;
      if (e.linkCount > 1) {
        node.links.add(HardLink(e.name, e.device, e.inode, e.allocated, e.modified, e.opened));
        continue;
      }
      node.own += e.allocated;
      if (e.allocated >= foldBelow)
        node.bigFiles.add(BigFile(e.name, e.allocated, e.modified, e.opened));
    }
  }

  final open = Set<DirNode>.identity();
  for (final job in stack) {
    DirNode? n = job.parent;
    while (n != null && open.add(n)) {
      n = n.parent;
    }
  }
  _fold(root, open);
  return _Done(order.id, root, stack, folders, files, bytes, unreadable);
}

void _mark(DirNode node, String name) {
  if (markerNames.contains(name)) {
    node.markers.add(name);
    if (name == '.git') node.repoBelow = true;
  } else if (name.endsWith('.py')) {
    node.markers.add('*.py');
  } else if (name.endsWith('.tf')) {
    node.markers.add('*.tf');
  }
}

/// Merges small subtrees into their parent. Nodes in [open] are not complete yet.
/// Returns the bytes of the subtree, hard links included each time they appear.
int _fold(DirNode node, Set<DirNode> open) {
  var total = node.own;
  for (final l in node.links) {
    total += l.bytes;
  }
  final kept = <DirNode>[];
  for (final c in node.children) {
    final bytes = _fold(c, open);
    total += bytes;
    if (c.newest.isAfter(node.newest)) node.newest = c.newest;
    node.repoBelow |= c.repoBelow;
    if (bytes >= foldBelow || !c.readable || c.children.isNotEmpty || open.contains(c)) {
      kept.add(c);
      continue;
    }
    node.own += c.own;
    node.links.addAll(c.links);
    node.fileCount += c.fileCount;
  }
  node.children = kept;
  return node.measured = total;
}

/// Sorts, counts every hard link once, and adds up the subtree.
void _finish(DirNode node, Set<(int, int)> seen) {
  node.children.sort((a, b) => a.name.compareTo(b.name));
  node.bytes = node.own;
  for (final l in node.links) {
    if (!seen.add((l.device, l.inode))) continue;
    node.bytes += l.bytes;
    if (l.bytes >= foldBelow) node.bigFiles.add(BigFile(l.name, l.bytes, l.modified, l.opened));
  }
  node.links = const [];
  for (final c in node.children) {
    _finish(c, seen);
    node.bytes += c.bytes;
    node.fileCount += c.fileCount;
  }
}
