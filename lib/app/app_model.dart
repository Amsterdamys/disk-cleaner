import 'package:flutter/foundation.dart';

import '../engine/analysis.dart';
import '../engine/disk/disk_reader.dart';
import '../engine/evidence/usage.dart';
import '../engine/execute/executor.dart';
import '../engine/guard/decompose.dart';
import '../engine/items/item.dart';
import '../engine/plan/plan.dart';
import '../engine/plan/shelf.dart';
import '../engine/plan/solver.dart';
import '../engine/platform/platform_services.dart';
import '../engine/scan/scanner.dart';
import '../engine/store/store.dart';
import '../engine/verdict/judge.dart';
import '../engine/wire.dart';

/// The three ways the Overview lists what is on the disk.
enum OverviewView { groups, biggest, folders }

enum Screen { overview, whatCanGo, plan, history, settings }

typedef AnalyseDisk = Future<Analysis> Function(
  Settings settings,
  VolumeFacts volume,
  List<RunningApp> apps,
  int expectedFiles, {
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
    this.saved,
    this.clock = DateTime.now,
  }) : problem = store.lastProblem,
       settings = store.loadSettings(),
       history = store.history();

  final PlatformServices platform;
  final Store store;
  final DiskReader disk;
  final String home;
  final DateTime Function() clock;

  /// Where the last result is kept for the next start.
  final SavedScan? saved;
  final AnalyseDisk _analyse;
  final RunPlan _run;

  Screen screen = Screen.overview;

  VolumeFacts? volume;
  bool fullDiskAccess = true;

  /// The last finished scan. It stays while the next one runs. A new one is made only when
  /// the person asks for it.
  Analysis? analysis;
  ScanProgress? scanning;
  DateTime scanStarted = DateTime(0);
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

  /// What "What can go" shows. [selectedId] is an item, or a group of them.
  Shelf? shelfFilter;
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
    analysis = saved?.load();
    await _refresh();
    _changed();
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

  /// Whether the details were opened from the Overview, so that there is a way back.
  bool fromOverview = false;

  /// What is open on the Overview; it is kept while another screen shows.
  OverviewView overviewView = OverviewView.groups;
  final overviewOpen = <String>{};

  void toggleOverview(String id) {
    if (!overviewOpen.remove(id)) overviewOpen.add(id);
    _changed();
  }

  void showOverview(OverviewView view) {
    overviewView = view;
    _changed();
  }

  void go(Screen to) {
    fromOverview = false;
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
    scanStarted = clock();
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
        analysis?.files ?? 0,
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

  // The plan

  /// Prepares a plan that frees [goal] bytes; 0 means everything safe.
  void prepare(int goal) {
    if (analysis == null || removing) return;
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

  /// Puts all of [items] that may go into the plan, each with its smallest action.
  void addAll(Iterable<JudgedItem> items) {
    final a = analysis;
    if (a == null || removing) return;
    report = null;
    final wanted = {for (final j in items) j.item.id};
    final fresh = plan == null;
    plan ??= makePlan(a.items, goal, disk, clock());
    for (final r in plan!.rows) {
      if (wanted.contains(r.item.item.id)) {
        r.selected = true;
      } else if (fresh) {
        r.selected = false;
      }
    }
    _changed();
  }

  void removeAll(Iterable<JudgedItem> items) {
    final gone = {for (final j in items) j.item.id};
    toggleAll(plan?.rows.where((r) => gone.contains(r.item.item.id)) ?? const [], false);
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
    await _refresh();
    if (report case final r?) _takeOut(r);
    reloadHistory();
  }

  /// Takes what [r] removed out of the result, so that it need not be read again.
  void _takeOut(RunReport r) {
    final a = analysis;
    if (a == null) return;
    analysis = a.after({
      for (final row in r.rows)
        if (row.done) row.row.item.item.id: row.row.action,
    }, volume ?? a.volume);
    _keep();
  }

  void _keep() {
    if (analysis case final a?) saved?.save(a);
  }

  void closeReport() {
    report = null;
    _changed();
  }

  // What can go

  void openCategory(String name) => _details(category: name);

  /// Opens the things of one category that are on one shelf, at the thing [id].
  void openGroup(Shelf shelf, String name, {String? id}) =>
      _details(shelf: shelf, category: name, id: id);

  void openItem(String id) => _details(id: id);

  void _details({Shelf? shelf, String? category, String? id}) {
    shelfFilter = shelf;
    categoryFilter = category;
    search = '';
    selectedId = id;
    fromOverview = fromOverview || screen == Screen.overview;
    screen = Screen.whatCanGo;
    _changed();
  }

  void filter({Shelf? shelf, String? category, String? search}) {
    shelfFilter = shelf;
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
      _keep();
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
