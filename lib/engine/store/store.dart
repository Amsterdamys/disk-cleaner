import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../items/item.dart';
import '../scan/tree.dart';
import '../verdict/judge.dart';

class HistoryEntry {
  const HistoryEntry({
    this.id,
    required this.time,
    required this.title,
    required this.reason,
    required this.method,
    required this.paths,
    required this.expected,
    required this.freed,
    this.trashed = const {},
    this.error,
    this.restored = const {},
    this.restore = '',
  });

  final int? id;
  final DateTime time;
  final String title;

  /// The verdict's reason at the time.
  final String reason;
  final Method method;
  final List<String> paths;
  final int expected, freed;

  /// Where each path is in the Trash.
  final Map<String, String> trashed;
  final String? error;

  /// Paths that were brought back.
  final Set<String> restored;

  /// How to get it back when it is not in the Trash.
  final String restore;

  HistoryEntry copyWith({
    int? id,
    int? freed,
    Map<String, String>? trashed,
    String? error,
    Set<String>? restored,
  }) => HistoryEntry(
    id: id ?? this.id,
    time: time,
    title: title,
    reason: reason,
    method: method,
    paths: paths,
    expected: expected,
    freed: freed ?? this.freed,
    trashed: trashed ?? this.trashed,
    error: error ?? this.error,
    restored: restored ?? this.restored,
    restore: restore,
  );
}

class Settings {
  const Settings({
    this.targetBytes,
    this.staleDays = 90,
    this.candidateBytes = 500000000,
    this.neverTouch = const [],
  });

  /// Null until chosen: 15% of the disk.
  final int? targetBytes;
  final int staleDays, candidateBytes;
  final List<String> neverTouch;

  Settings copyWith({
    int? targetBytes,
    int? staleDays,
    int? candidateBytes,
    List<String>? neverTouch,
  }) => Settings(
    targetBytes: targetBytes ?? this.targetBytes,
    staleDays: staleDays ?? this.staleDays,
    candidateBytes: candidateBytes ?? this.candidateBytes,
    neverTouch: neverTouch ?? this.neverTouch,
  );
}

class ScanRecord {
  const ScanRecord(this.id, this.finished, this.used, this.free);
  final int id;
  final DateTime finished;
  final int used, free;
}

/// SQLite. The disk may be full when this app is needed most, so a write that fails returns
/// false or null and sets [lastProblem]; it never throws.
class Store {
  Store._(this._db, {this._folder, this._notSaved}) {
    _db.execute('PRAGMA foreign_keys = ON; PRAGMA busy_timeout = 3000;');
    // Only when needed: on a full disk an existing database must still open.
    if (_db.userVersion != 1) _db.execute(_schema);
  }

  factory Store.memory() => Store._(sqlite3.openInMemory());

  factory Store.open(String folder) {
    final path = '$folder/disk-cleaner.db';
    for (var attempt = 0; attempt < 2; attempt++) {
      Database? db;
      try {
        Directory(folder).createSync(recursive: true);
        db = sqlite3.open(path);
        return Store._(db, folder: folder);
      } on SqliteException catch (e) {
        db?.close();
        // 11 and 26: damaged, or not a database.
        if (attempt > 0 || (e.resultCode != 11 && e.resultCode != 26))
          return _fallback(folder, e.message);
        try {
          File(path).renameSync('$path.damaged');
        } on FileSystemException catch (e) {
          return _fallback(folder, e.message);
        }
      } on FileSystemException catch (e) {
        return _fallback(folder, e.message);
      }
    }
    return _fallback(folder, 'the database could not be opened');
  }

  static Store _fallback(String folder, String why) {
    final store = Store._(
      sqlite3.openInMemory(),
      folder: folder,
      notSaved:
          'History and settings cannot be saved right now, and are kept only until the app is '
          'closed: $why',
    );
    // Ids that no saved row has, so that the rows can move to the real file as they are.
    store._db.execute("INSERT INTO sqlite_sequence VALUES ('history', ?)", [
      DateTime.now().microsecondsSinceEpoch,
    ]);
    return store;
  }

  /// Moves what is only in memory to the real file, when that can be opened by now. Returns
  /// whether everything is saved.
  bool retry() {
    if (_notSaved == null) return true;
    final real = Store.open(_folder!);
    var moved = real._notSaved == null;
    if (moved) {
      final rows = history();
      moved =
          real._write(() {
            for (final e in rows) {
              real._db.execute(
                'INSERT OR REPLACE INTO history ($_columns, id) VALUES ($_marks, ?)',
                [..._values(e), e.id],
              );
            }
            return true;
          }) ??
          false;
    }
    if (moved && _settingsSaved) {
      final mine = loadSettings(), saved = real.loadSettings();
      moved = real.saveSettings(
        mine.copyWith(
          targetBytes: mine.targetBytes ?? saved.targetBytes,
          neverTouch: {...saved.neverTouch, ...mine.neverTouch}.toList(),
        ),
      );
    }
    if (!moved) {
      real.close();
      return false;
    }
    _db.close();
    _db = real._db;
    _notSaved = null;
    _problem = null;
    return true;
  }

  static const _schema = '''
    PRAGMA user_version = 1;
    CREATE TABLE IF NOT EXISTS scans (
      id INTEGER PRIMARY KEY AUTOINCREMENT, started INTEGER NOT NULL, finished INTEGER NOT NULL,
      used INTEGER NOT NULL, free INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS dirs (
      scan INTEGER NOT NULL REFERENCES scans(id) ON DELETE CASCADE,
      path TEXT NOT NULL, bytes INTEGER NOT NULL, files INTEGER NOT NULL);
    CREATE INDEX IF NOT EXISTS dirs_scan ON dirs(scan);
    CREATE TABLE IF NOT EXISTS items (
      scan INTEGER NOT NULL REFERENCES scans(id) ON DELETE CASCADE,
      item TEXT NOT NULL, rule TEXT NOT NULL, title TEXT NOT NULL, category TEXT NOT NULL,
      class TEXT NOT NULL, bytes INTEGER NOT NULL, tier TEXT NOT NULL, reason TEXT NOT NULL);
    CREATE INDEX IF NOT EXISTS items_scan ON items(scan);
    CREATE TABLE IF NOT EXISTS history (
      id INTEGER PRIMARY KEY AUTOINCREMENT, time INTEGER NOT NULL, title TEXT NOT NULL,
      reason TEXT NOT NULL, method TEXT NOT NULL, paths TEXT NOT NULL, expected INTEGER NOT NULL,
      freed INTEGER NOT NULL, trashed TEXT NOT NULL, error TEXT, restored TEXT NOT NULL,
      restore TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
  ''';

  Database _db;
  final String? _folder;
  String? _notSaved, _problem;
  bool _settingsSaved = false;

  /// Why everything is only in memory; null when it is not.
  String? get notSaved => _notSaved;

  /// Why the last write was not saved, in words for the user.
  String? get lastProblem => _problem ?? _notSaved;

  static const _keptScans = 30;
  static const _folderFrom = 10000000;

  void close() => _db.close();

  T? _write<T>(T Function() body) {
    try {
      _db.execute('BEGIN IMMEDIATE');
      final result = body();
      _db.execute('COMMIT');
      _problem = null;
      return result;
    } on SqliteException catch (e) {
      try {
        if (!_db.autocommit) _db.execute('ROLLBACK');
      } on SqliteException {
        // The failed statement already ended the transaction.
      }
      // 13: no room, in the file or on the disk.
      _problem = e.resultCode == 13
          ? 'History could not be saved: the disk is full.'
          : 'History could not be saved: ${e.message}';
      return null;
    }
  }

  bool saveScan(ScanResult scan, List<JudgedItem> items, int used, int free) =>
      _write(() {
        _db.execute('INSERT INTO scans (started, finished, used, free) VALUES (?, ?, ?, ?)', [
          scan.started.millisecondsSinceEpoch,
          scan.finished.millisecondsSinceEpoch,
          used,
          free,
        ]);
        final id = _db.lastInsertRowId;
        final dir = _db.prepare('INSERT INTO dirs VALUES (?, ?, ?, ?)');
        final item = _db.prepare('INSERT INTO items VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)');
        try {
          void save(DirNode n, String path) {
            if (n.bytes < _folderFrom) return;
            dir.execute([id, path, n.bytes, n.fileCount]);
            for (final c in n.children) {
              save(c, '$path/${c.name}');
            }
          }

          for (final r in scan.roots) {
            save(r, r.name);
          }
          for (final JudgedItem(item: i, verdict: v) in items) {
            item.execute([
              id,
              i.id,
              i.ruleId,
              i.title,
              i.category,
              i.cls.name,
              i.bytes,
              v.tier.name,
              v.reason, //
            ]);
          }
        } finally {
          dir.close();
          item.close();
        }
        _db.execute(
          'DELETE FROM scans WHERE id NOT IN (SELECT id FROM scans ORDER BY id DESC LIMIT ?)',
          [_keptScans],
        );
        return true;
      }) ??
      false;

  /// Newest first.
  List<ScanRecord> scans() => [
    for (final r in _db.select('SELECT id, finished, used, free FROM scans ORDER BY id DESC'))
      ScanRecord(
        r['id'] as int,
        DateTime.fromMillisecondsSinceEpoch(r['finished'] as int),
        r['used'] as int,
        r['free'] as int,
      ),
  ];

  Map<String, int> folders(int scan) => {
    for (final r in _db.select('SELECT path, bytes FROM dirs WHERE scan = ?', [scan]))
      r['path'] as String: r['bytes'] as int,
  };

  int countItems() => _db.select('SELECT count(*) AS n FROM items').single['n'] as int;

  static List<Object?> _values(HistoryEntry e) => [
    e.time.millisecondsSinceEpoch, e.title, e.reason, e.method.name, jsonEncode(e.paths), //
    e.expected, e.freed, jsonEncode(e.trashed), e.error, jsonEncode(e.restored.toList()),
    e.restore,
  ];

  static const _columns =
      'time, title, reason, method, paths, expected, freed, trashed, error, restored, restore';
  static const _marks = '?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?';

  /// The new id, or null when it could not be saved.
  int? addHistory(HistoryEntry e) => _write(() {
    _db.execute('INSERT INTO history ($_columns) VALUES ($_marks)', _values(e));
    return _db.lastInsertRowId;
  });

  bool updateHistory(int id, HistoryEntry e) =>
      _write(() {
        _db.execute(
          'UPDATE history SET time = ?, title = ?, reason = ?, method = ?, paths = ?, '
          'expected = ?, freed = ?, trashed = ?, error = ?, restored = ?, restore = ? '
          'WHERE id = ?',
          [..._values(e), id],
        );
        return _db.updatedRows == 1;
      }) ??
      false;

  /// Newest first.
  List<HistoryEntry> history() => [
    for (final r in _db.select('SELECT * FROM history ORDER BY time DESC, id DESC'))
      HistoryEntry(
        id: r['id'] as int,
        time: DateTime.fromMillisecondsSinceEpoch(r['time'] as int),
        title: r['title'] as String,
        reason: r['reason'] as String,
        method: Method.values.byName(r['method'] as String),
        paths: (jsonDecode(r['paths'] as String) as List).cast(),
        expected: r['expected'] as int,
        freed: r['freed'] as int,
        trashed: (jsonDecode(r['trashed'] as String) as Map).cast(),
        error: r['error'] as String?,
        restored: (jsonDecode(r['restored'] as String) as List).cast<String>().toSet(),
        restore: r['restore'] as String,
      ),
  ];

  Settings loadSettings() {
    final v = {
      for (final r in _db.select('SELECT key, value FROM settings'))
        r['key'] as String: jsonDecode(r['value'] as String),
    };
    const d = Settings();
    return Settings(
      targetBytes: v['targetBytes'] as int?,
      staleDays: v['staleDays'] as int? ?? d.staleDays,
      candidateBytes: v['candidateBytes'] as int? ?? d.candidateBytes,
      neverTouch: (v['neverTouch'] as List?)?.cast() ?? d.neverTouch,
    );
  }

  bool saveSettings(Settings s) =>
      _write(() {
        for (final MapEntry(:key, :value) in {
          'targetBytes': s.targetBytes,
          'staleDays': s.staleDays,
          'candidateBytes': s.candidateBytes,
          'neverTouch': s.neverTouch,
        }.entries) {
          _db.execute('INSERT OR REPLACE INTO settings VALUES (?, ?)', [key, jsonEncode(value)]);
        }
        return _settingsSaved = true;
      }) ??
      false;

  /// Lets the database grow by a few pages only, as if the disk were full.
  void limitSizeForTest() {
    final pages = _db.select('PRAGMA page_count').single.values.single as int;
    _db.execute('PRAGMA max_page_count = ${pages + 4}');
  }
}
