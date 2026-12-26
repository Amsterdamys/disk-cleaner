/// A scan and its result as text: between the scan's own engine and the window, and on disk
/// for the next start.
library;

import 'dart:convert';
import 'dart:io';

import 'analysis.dart';
import 'evidence/usage.dart';
import 'items/item.dart';
import 'kb/paths.dart';
import 'kb/rule.dart';
import 'platform/platform_services.dart';
import 'store/store.dart';
import 'verdict/judge.dart';

typedef Json = Map<String, Object?>;

/// Raised when a field changes its meaning: an older file is then left alone.
const _version = 1;

/// Everything a scan has to be told.
class ScanRequest {
  const ScanRequest({
    required this.paths,
    required this.settings,
    required this.volume,
    required this.apps,
    required this.ruleTexts,
    required this.appData,
    required this.now,
    this.roots,
    this.storeFolder,
    this.expectedFiles = 0,
  });

  factory ScanRequest.fromJson(Json j) {
    final p = j['paths']! as Json;
    final s = j['settings']! as Json;
    return ScanRequest(
      paths: UserPaths(
        home: p['home']! as String,
        temp: p['temp']! as String,
        cache: p['cache']! as String,
        uid: p['uid']! as int,
        variables: (p['variables']! as Map).cast(),
      ),
      settings: Settings(
        targetBytes: s['target'] as int?,
        staleDays: s['stale']! as int,
        candidateBytes: s['candidate']! as int,
        neverTouch: _texts(s['never']),
      ),
      volume: _volumeFrom(j['volume']! as List),
      apps: [for (final a in j['apps']! as List) RunningApp(a[0] as String, a[1] as String)],
      ruleTexts: (j['rules']! as Map).cast(),
      appData: j['appData']! as String,
      now: _time(j['now'])!,
      roots: j['roots'] == null ? null : _texts(j['roots']),
      storeFolder: j['store'] as String?,
      expectedFiles: j['expected']! as int,
    );
  }

  final UserPaths paths;
  final Settings settings;
  final VolumeFacts volume;
  final List<RunningApp> apps;
  final Map<String, String> ruleTexts;
  final String appData;
  final DateTime now;
  final List<String>? roots;
  final String? storeFolder;
  final int expectedFiles;

  Json toJson() => {
    'paths': {
      'home': paths.home,
      'temp': paths.temp,
      'cache': paths.cache,
      'uid': paths.uid,
      'variables': paths.variables,
    },
    'settings': {
      'target': settings.targetBytes,
      'stale': settings.staleDays,
      'candidate': settings.candidateBytes,
      'never': settings.neverTouch,
    },
    'volume': _volume(volume),
    'apps': [
      for (final a in apps) [a.bundleId, a.name],
    ],
    'rules': ruleTexts,
    'appData': appData,
    'now': now.microsecondsSinceEpoch,
    'roots': roots,
    'store': storeFolder,
    'expected': expectedFiles,
  };
}

String encodeAnalysis(Analysis a) => jsonEncode({
  'v': _version,
  'finished': a.finished.microsecondsSinceEpoch,
  'at': a.at.microsecondsSinceEpoch,
  'files': a.files,
  'volume': _volume(a.volume),
  'unread': a.unreadBytes,
  'unreadable': a.unreadable,
  'problem': a.historyProblem,
  'tree': [for (final r in a.tree) _row(r)],
  'items': [
    for (final j in a.items)
      {
        ..._item(j.item),
        'verdict': j.verdict.tier.name,
        'why': j.verdict.reason,
        'later': j.verdict.later,
      },
  ],
});

/// Throws when [text] is something else, or from another version of the app.
Analysis decodeAnalysis(String text) {
  final j = jsonDecode(text) as Json;
  if (j['v'] != _version) throw const FormatException('another version');
  return Analysis.of(
    finished: _time(j['finished'])!,
    at: _time(j['at']),
    files: j['files']! as int,
    volume: _volumeFrom(j['volume']! as List),
    unreadBytes: j['unread']! as int,
    unreadable: _texts(j['unreadable']),
    historyProblem: j['problem'] as String?,
    tree: [for (final r in j['tree']! as List) _rowFrom(r as List)],
    items: [
      for (final i in (j['items']! as List).cast<Json>())
        JudgedItem(
          _itemFrom(i),
          Verdict(
            Tier.values.byName(i['verdict']! as String),
            i['why']! as String,
            later: i['later'] as bool? ?? false, // not in results of older versions
          ),
        ),
    ],
  );
}

/// The last result, kept for the next start. Losing it only costs a new scan, so nothing here
/// ever fails loudly.
class SavedScan {
  SavedScan(String folder) : _file = File('$folder/last-scan.json');
  final File _file;

  Analysis? load() {
    try {
      return decodeAnalysis(_file.readAsStringSync());
      // Whatever is wrong with the file, the answer is the same.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  void save(Analysis a) => saveText(encodeAnalysis(a));

  void saveText(String text) {
    try {
      // Never half a file: the disk may be full.
      final next = File('${_file.path}.new')..writeAsStringSync(text, flush: true);
      next.renameSync(_file.path);
    } on FileSystemException {
      // The old one stays.
    }
  }
}

DateTime? _time(Object? us) => us == null ? null : DateTime.fromMicrosecondsSinceEpoch(us as int);
List<String> _texts(Object? list) => (list! as List).cast<String>();
List<int> _volume(VolumeFacts v) => [v.total, v.free, v.purgeable];
VolumeFacts _volumeFrom(List<Object?> v) =>
    VolumeFacts(total: v[0]! as int, free: v[1]! as int, purgeable: v[2]! as int);

List<Object?> _row(TreeRow r) => [
  r.path, r.name, r.bytes, r.itemId, r.tier?.name, //
  [for (final c in r.children) _row(c)],
];

TreeRow _rowFrom(List<Object?> r) => TreeRow(
  r[0]! as String,
  r[1]! as String,
  r[2]! as int,
  [for (final c in r[5]! as List) _rowFrom(c as List)],
  itemId: r[3] as String?,
  tier: r[4] == null ? null : Tier.values.byName(r[4]! as String),
);

Json _item(Item i) => {
  'id': i.id,
  'rule': i.ruleId,
  'title': i.title,
  'category': i.category,
  'owner': i.ownerName,
  'what': i.what,
  'consequence': i.consequence,
  'cls': i.cls.name,
  'paths': i.paths,
  'bytes': i.bytes,
  'actions': [
    for (final a in i.actions)
      {
        'id': a.id,
        'label': a.label,
        'method': a.method.name,
        'paths': a.paths,
        'bytes': a.bytes,
        'keep': a.keep,
        'sizes': a.sizes,
      },
  ],
  'restore': [i.restore.text, i.restore.minutes, i.restore.dataLost],
  'tier': i.tier.base.name,
  'tierWhy': i.tier.reason,
  'when': {
    for (final MapEntry(key: t, value: w) in i.tier.when.entries)
      t.name: [w.unusedDays, w.unchangedHours, w.ownedByUser],
  },
  'used': i.lastUsed?.microsecondsSinceEpoch,
  'held': [i.held.lockFiles, i.held.processName, i.held.argsContain, i.held.ownerRunning],
  'lock': i.lockFile,
  'candidate': i.candidate,
  'git': i.checkGit,
  'mine': i.ownedByUser,
  'running': i.ownerRunningName,
  'copyOf': i.worktreeOf,
  'refusal': i.refusal,
  'evidence': [
    for (final e in i.evidence) [e.fact, e.source],
  ],
};

Item _itemFrom(Json i) {
  final restore = i['restore']! as List;
  final held = i['held']! as List;
  return Item(
    id: i['id']! as String,
    ruleId: i['rule']! as String,
    title: i['title']! as String,
    category: i['category']! as String,
    ownerName: i['owner']! as String,
    what: i['what']! as String,
    consequence: i['consequence']! as String,
    cls: ItemClass.values.byName(i['cls']! as String),
    paths: _texts(i['paths']),
    bytes: i['bytes']! as int,
    actions: [
      for (final a in (i['actions']! as List).cast<Json>())
        ItemAction(
          id: a['id']! as String,
          label: a['label']! as String,
          method: Method.values.byName(a['method']! as String),
          paths: _texts(a['paths']),
          bytes: a['bytes']! as int,
          keep: _texts(a['keep']),
          sizes: (a['sizes']! as Map).cast(),
        ),
    ],
    restore: RestoreInfo(
      restore[0] as String,
      minutes: restore[1] as int,
      dataLost: restore[2] as bool,
    ),
    tier: TierRule(Tier.values.byName(i['tier']! as String), {
      for (final MapEntry(key: t, value: w) in (i['when']! as Map<String, Object?>).entries)
        Tier.values.byName(t): TierWhen(
          unusedDays: (w! as List)[0] as int?,
          unchangedHours: (w as List)[1] as int?,
          ownedByUser: w[2] as bool,
        ),
    }, i['tierWhy'] as String?),
    lastUsed: _time(i['used']),
    held: HeldBy(
      lockFiles: _texts(held[0]),
      processName: held[1] as String?,
      argsContain: held[2] as String?,
      ownerRunning: held[3] as bool,
    ),
    lockFile: i['lock'] as String?,
    candidate: i['candidate']! as bool,
    checkGit: i['git']! as bool,
    ownedByUser: i['mine']! as bool,
    ownerRunningName: i['running'] as String?,
    worktreeOf: i['copyOf'] as String?,
    refusal: i['refusal'] as String?,
    evidence: [
      for (final e in i['evidence']! as List) Evidence((e as List)[0] as String, e[1] as String),
    ],
  );
}
