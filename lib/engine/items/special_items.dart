import '../disk/entry.dart';
import '../disk/size.dart';
import '../evidence/usage.dart';
import '../format.dart';
import '../kb/path_pattern.dart';
import '../kb/rule.dart';
import 'claims.dart';
import 'item.dart';
import 'recogniser.dart';

/// Every folder in the user's Caches and Logs that no rule knows better.
Iterable<Claim> cacheClaims(RecogniserInput input, Claims claims, List<Item> items) sync* {
  for (final (folder, logs) in const [('Caches', false), ('Logs', true)]) {
    final path = '${input.paths.home}/Library/$folder';
    for (final c in input.scan.find(path)?.children ?? const []) {
      final at = '$path/${c.name}';
      yield Claim(PathMatch.folder(c, at, const {}), 0, (bytes) {
        final item = _cache(input, claims, at, c.name, c.newest, bytes, logs: logs);
        if (item != null) items.add(item);
      });
    }
  }
}

Item? _cache(
  RecogniserInput input,
  Claims claims,
  String path,
  String entry,
  DateTime newest,
  int bytes, {
  required bool logs,
}) {
  final app = runningOwner(entry, input.apps);
  final name = app?.name ?? entry;
  final ofSystem = entry.startsWith('com.apple.') || entry == 'CloudKit';
  final action = resolveAction(
    input,
    claims,
    const ActionSpec(
      id: 'clear',
      label: 'Empty it',
      method: Method.deleteContents,
      keep: ['LocalHistory'], // JetBrains editors keep undo history among their caches
    ),
    [path],
    const {},
    bytes,
  );
  return Item(
    id: 'app.${logs ? 'logs' : 'cache'}:${input.short(path)}',
    ruleId: logs ? 'app.logs' : 'app.cache',
    title: '${logs ? 'Logs' : 'Cache'} of $name',
    category: 'App caches and logs',
    ownerName: name,
    what: logs
        ? 'Notes that “$name” wrote about what it did. People read them only to find a fault.'
        : 'Files that “$name” keeps so that it runs faster.',
    consequence: ofSystem
        ? 'A part of macOS keeps this. It makes it again, but something may be slow or sign in '
              'again once.'
        : logs
        ? 'Nothing breaks. Old notes about faults are gone.'
        : 'Nothing breaks. The app may be slower once.',
    cls: ItemClass.cache,
    paths: [path],
    bytes: bytes,
    actions: [?action],
    restore: const RestoreInfo('Nothing to do: the app makes it again by itself.', minutes: 1),
    tier: TierRule(ofSystem ? Tier.t2 : Tier.t0),
    lastUsed: newest,
    held: const HeldBy(ownerRunning: true),
    ownerRunningName: app?.name,
    evidence: [
      Evidence(
        'It is in the folder for ${logs ? 'logs' : 'caches'}: ${input.short(path)}',
        'where macOS asks apps to keep them',
      ),
      Evidence('Last changed ${formatAge(newest, input.now)}', 'file dates'),
    ],
  );
}

Iterable<Item> trashItems(RecogniserInput input, Claims claims) sync* {
  final disk = input.disk;
  final folders = [
    '${input.paths.home}/.Trash',
    for (final v in disk.list('/Volumes').entries)
      if (v.type == EntryType.dir) '/Volumes/${v.name}/.Trashes/${input.paths.uid}',
  ];
  for (final path in folders) {
    if (disk.stat(path) == null) continue;
    final listing = disk.list(path);
    final things = listing.entries.where((e) => e.name != '.DS_Store').length;
    final node = input.scan.find(path);
    if (node != null) claims.takeFolder(node, path);
    final bytes = node?.bytes ?? sizeOf(disk, path);
    if (listing.readable && things == 0) continue;
    final volume = path.startsWith('/Volumes/') ? path.split('/')[2] : null;
    final arrived = disk.stat(path)!.modified;
    yield Item(
      id: 'trash:${input.short(path)}',
      ruleId: 'trash',
      title: volume == null ? 'Trash' : 'Trash on $volume',
      category: 'Trash',
      ownerName: 'You',
      what: listing.readable
          ? '$things ${things == 1 ? 'thing' : 'things'} you or an app moved to the Trash.'
          : 'macOS does not let this app look into the Trash. Allow Full Disk Access in System '
                'Settings to see and empty it.',
      consequence:
          'Everything in it is gone for good. Look inside first: it is the way back for '
          'whatever was removed.',
      cls: ItemClass.personal,
      paths: [path],
      bytes: bytes,
      actions: [
        if (listing.readable)
          ItemAction(
            id: 'empty',
            label: 'Empty it',
            method: Method.emptyTrash,
            paths: [path],
            bytes: bytes,
          ),
      ],
      restore: const RestoreInfo('Cannot be brought back.', dataLost: true),
      tier: TierRule(listing.readable ? Tier.t1 : Tier.notOffered),
      lastUsed: arrived,
      evidence: [
        Evidence('Something last changed in it ${formatAge(arrived, input.now)}', 'folder date'),
      ],
    );
  }
}
