import 'dart:async';

import 'package:flutter/foundation.dart';

import '../engine/analysis.dart';
import '../engine/disk/disk_reader.dart';
import '../engine/evidence/usage.dart';
import '../engine/execute/executor.dart';
import '../engine/guard/decompose.dart';
import '../engine/items/item.dart';
import '../engine/plan/plan.dart';
import '../engine/plan/solver.dart';
import '../engine/platform/platform_services.dart';
import '../engine/scan/scanner.dart';
import '../engine/store/store.dart';
import '../engine/verdict/judge.dart';

enum Screen { overview, whatCanGo, plan, history, settings }

typedef AnalyseDisk = Future<Analysis> Function(
  Settings settings,
  VolumeFacts volume,
  List<RunningApp> apps, {
  required void Function(ScanProgress) onProgress,
  required CancelToken cancel,
});

typedef RunPlan = Future<RunReport> Function(
  Settings settings,
  Plan plan, {
  required bool dryRun,
  required void Function(int done, int total, String title) onProgress,
});

/// What a run is doing now.
typedef RunProgress = ({int done, int total, String title, bool dryRun});

/// What the screens show, and everything a person can do with it.
class AppModel extends ChangeNotifier {
  AppModel({
    required this.platform,
    required this.store,
    required this.disk,
    required this.home,
    required this._analyse,
    required this._run,
    this.clock = DateTime.now,
  }) : problem = store.lastProblem,
       settings = store.loadSettings(),
       history = store.history();

  final PlatformServices platform;
  final Store store;
  final DiskReader disk;
  final String home;
  final DateTime Function() clock;
  final AnalyseDisk _analyse;
  final RunPlan _run;

  Screen screen = Screen.overview;

  VolumeFacts? volume;
  bool fullDiskAccess = true;

  /// The last finished scan. It stays while the next one runs.
  Analysis? analysis;
  ScanProgress? scanning;
  CancelToken? _cancel;
  Future<void>? _scan;

  Plan? plan;
  RunReport? report;
  RunProgress? running;
  bool get removing => running != null;

  Settings settings;

  /// A setting changed that shows only after the next scan.
  bool needsScan = false;
  List<HistoryEntry> history;

  /// Something that went wrong, for the person to read.
  String? problem;

  /// What "What can go" shows.
  Tier? tierFilter;
  String? categoryFilter;
  String search = '';
  String? selectedId;

  bool _disposed = false;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    cancelScan();
    super.dispose();
  }

  int get target => settings.targetBytes ?? defaultTarget(volume?.total ?? 0);

  /// How much is missing to the target.
  int get goal {
    final v = volume;
    return v == null || v.free >= target ? 0 : target - v.free;
  }

  Future<void> start() async {
    await _refresh();
    _changed();
    if (store.scans().isNotEmpty) await scan();
  }

  Future<void> _refresh() async {
    try {
      final (facts, access) = await (platform.volumeFacts(home), platform.fullDiskAccess()).wait;
      volume = facts;
      fullDiskAccess = access;
    } on Object catch (e) {
      problem = 'macOS did not say how full the disk is: $e';
    }
  }

  void go(Screen to) {
    screen = to;
    _changed();
  }

  void say(String what) {
    problem = what;
    _changed();
  }

  void dismissProblem() {
    problem = null;
    _changed();
  }

  // Scanning

  Future<void> scan() async {
    if (removing || _scan != null) return;
    final done = _runScan();
    _scan = done;
    await done;
  }

  Future<void> _runScan() async {
    final cancel = _cancel = CancelToken();
    scanning = const ScanProgress(0, '');
    if (store.notSaved == null || problem != store.notSaved) problem = null;
    needsScan = false;
    _changed();
    try {
      await _refresh();
      final apps = await platform.runningApps();
      final facts = volume;
      if (facts == null) return;
      final result = await _analyse(
        settings,
        facts,
        apps,
        onProgress: (p) {
          if (cancel.cancelled) return;
          scanning = p;
          _changed();
        },
        cancel: cancel,
      );
      analysis = result;
      _saveAgain();
      problem = result.historyProblem ?? problem;
      if (!removing && plan != null) plan = _samePlan(plan!, result);
    } on ScanCancelled {
      // The old result stays.
    } on Object catch (e) {
      problem = 'The scan did not finish: $e';
    } finally {
      scanning = null;
      _cancel = null;
      _scan = null;
      _changed();
    }
  }

  void cancelScan() => _cancel?.cancel();

  /// Moves history and settings to the disk when they were only in memory until now.
  void _saveAgain() {
    final was = store.notSaved;
    if (was == null || !store.retry()) return;
    if (problem == was) problem = null;
    settings = store.loadSettings();
    history = store.history();
  }

  /// Things change: what was read longer ago is not a ground to remove anything.
  static const _fresh = Duration(hours: 1);
  bool get _old => analysis == null || clock().difference(analysis!.finished) > _fresh;

  Future<bool> _readAgain() async {
    go(Screen.overview);
    await (_scan ?? scan());
    return !_old;
  }

  // The plan

  /// Prepares a plan that frees [goal] bytes; 0 means everything safe.
  Future<void> prepare(int goal) async {
    if (analysis == null || removing) return;
    if (_old && !await _readAgain()) return;
    plan = makePlan(analysis!.items, goal, disk, clock());
    report = null;
    go(Screen.plan);
  }

  /// [old] with the same choices on newer items. Nothing new is ticked by itself.
  Plan _samePlan(Plan old, Analysis a) {
    final before = {for (final r in old.rows) r.item.item.id: r};
    final fresh = makePlan(a.items, old.goal, disk, clock());
    return Plan(old.goal, [
      for (final r in fresh.rows)
        if (before[r.item.item.id] case final b?)
          _rowFor(r, b.action.id)..selected = b.selected
        else
          r..selected = false,
    ])..emptyAtEnd = old.emptyAtEnd;
  }

  PlanRow _rowFor(PlanRow row, String actionId) {
    if (row.action.id == actionId) return row;
    final action = row.item.item.actions.where((a) => a.id == actionId).firstOrNull;
    return action == null ? row : makeRow(row.item, action, disk);
  }

  void toggle(PlanRow row, bool on) => toggleAll([row], on);

  void toggleAll(Iterable<PlanRow> rows, bool on) {
    if (removing) return;
    for (final r in rows) {
      r.selected = on;
    }
    _changed();
  }

  void setEmptyAtEnd(bool on) {
    if (removing) return;
    plan?.emptyAtEnd = on;
    _changed();
  }

  void addToPlan(JudgedItem item, ItemAction action) {
    final a = analysis;
    if (a == null || removing || item.verdict.tier == Tier.notOffered) return;
    report = null;
    final base = plan ?? makePlan(a.items, goal, disk, clock());
    final fresh = plan == null;
    plan = Plan(base.goal, [
      for (final r in base.rows)
        if (r.item.item.id == item.item.id)
          _rowFor(r, action.id)..selected = true
        else
          fresh ? (r..selected = false) : r,
    ])..emptyAtEnd = base.emptyAtEnd;
    _changed();
  }

  void removeFromPlan(Item item) {
    toggleAll(plan?.rows.where((r) => r.item.item.id == item.id) ?? const [], false);
  }

  /// What the plan does with [item]; null when it leaves it alone.
  ItemAction? plannedAction(Item item) =>
      plan?.selected.where((r) => r.item.item.id == item.id).firstOrNull?.action;

  Future<void> confirm({bool dryRun = false}) async {
    final p = plan;
    if (p == null || removing || p.selected.isEmpty) return;
    if (!dryRun && _old) {
      if (!await _readAgain()) return;
      screen = Screen.plan;
      return say(
        'The disk was read more than an hour ago, so it was read again. Nothing was removed; '
        'please look at the plan once more.',
      );
    }
    running = (done: 0, total: p.selected.length, title: '', dryRun: dryRun);
    report = null;
    screen = Screen.plan;
    _changed();
    if (!dryRun && _scan != null) {
      cancelScan();
      await _scan;
    }
    try {
      report = await _run(
        settings,
        p,
        dryRun: dryRun,
        onProgress: (done, total, title) {
          running = (done: done, total: total, title: title, dryRun: dryRun);
          _changed();
        },
      );
    } on Object catch (e) {
      problem = 'The run stopped: $e. What was done until then is in History.';
    }
    running = null;
    if (dryRun) return _changed();
    plan = null;
    _saveAgain();
    reloadHistory();
    unawaited(scan());
  }

  void closeReport() {
    report = null;
    _changed();
  }

  // What can go

  void openCategory(String name) {
    categoryFilter = name;
    tierFilter = null;
    search = '';
    selectedId = null;
    go(Screen.whatCanGo);
  }

  void openItem(String id) {
    categoryFilter = null;
    tierFilter = null;
    search = '';
    selectedId = id;
    go(Screen.whatCanGo);
  }

  void filter({Tier? tier, String? category, String? search}) {
    tierFilter = tier;
    categoryFilter = category;
    this.search = search ?? this.search;
    _changed();
  }

  void select(String id) {
    selectedId = id;
    _changed();
  }

  // History and settings

  void reloadHistory() {
    history = store.history();
    _changed();
  }

  /// Whether [path] of [entry] can still be brought back.
  bool canRestore(HistoryEntry entry, String path) {
    final place = entry.trashed[path];
    return place != null && !entry.restored.contains(path) && disk.stat(place) != null;
  }

  /// Returns what went wrong, or null.
  Future<String?> restore(HistoryEntry entry, String path) async {
    final place = entry.trashed[path];
    if (place == null) return 'It is no longer in the Trash.';
    final why = await platform.restore(place, path);
    if (why != null) return why;
    final now = entry.copyWith(restored: {...entry.restored, path});
    if (now.id != null && !store.updateHistory(now.id!, now)) problem = store.lastProblem;
    history = [for (final e in history) e.id == entry.id ? now : e];
    await _refresh();
    _changed();
    return null;
  }

  void saveSettings(Settings to) {
    if (to.staleDays != settings.staleDays ||
        to.candidateBytes != settings.candidateBytes ||
        !listEquals(to.neverTouch, settings.neverTouch))
      needsScan = analysis != null;
    settings = to;
    if (!store.saveSettings(to)) problem = store.lastProblem;
    _changed();
  }

  /// Adds [path] to the never-touch list; it is not offered from now on. Returns why it was
  /// refused, or null.
  Future<String?> neverTouch(String path) async {
    var p = path.trim();
    if (p == '~' || p.startsWith('~/')) p = home + p.substring(1);
    while (p.length > 1 && p.endsWith('/')) {
      p = p.substring(0, p.length - 1);
    }
    final parts = p.split('/');
    if (!p.startsWith('/') || parts.contains('..') || parts.contains('.'))
      return 'Give the full path, starting with / or ~/.';
    if (p == '/') return 'That is the whole disk.';
    final real = disk.realPath(p);
    if (real == null) return 'There is nothing at $p.';
    p = real; // as the scan and the Guard will meet it
    if (settings.neverTouch.contains(p)) return null;

    final scanWasDue = needsScan;
    saveSettings(settings.copyWith(neverTouch: [...settings.neverTouch, p]));
    needsScan = scanWasDue; // it takes effect right here
    final kept = foldName(p);
    bool touches(Item item) => [
      ...item.paths,
      for (final a in item.actions) ...a.paths,
    ].map(foldName).any((x) => x == kept || x.startsWith('$kept/') || kept.startsWith('$x/'));
    if (analysis case final a?) {
      analysis = a.withItems([
        for (final j in a.items)
          touches(j.item)
              ? JudgedItem(j.item, const Verdict(Tier.notOffered, 'you chose to never touch it'))
              : j,
      ]);
    }
    if (plan case final old? when !removing) {
      plan = Plan(old.goal, [
        for (final r in old.rows)
          if (!touches(r.item.item)) r,
      ])..emptyAtEnd = old.emptyAtEnd;
    }
    _changed();
    return null;
  }

  void stopProtecting(String path) => saveSettings(
    settings.copyWith(
      neverTouch: [
        for (final p in settings.neverTouch)
          if (p != path) p,
      ],
    ),
  );
}
