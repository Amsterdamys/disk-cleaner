# Stage 1: Engine and First Screens Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A macOS app that scans the disk, explains what its built-in rules recognise, prepares a "Free me N GB" plan, removes only what the person approves, and keeps a history with restore.

**Architecture:** One Flutter app. `lib/engine` is plain Dart (scan → recognise → evidence → judge → plan → execute → verify), run off the UI isolate; `lib/app` is Flutter screens over view models; a small Swift channel does what only macOS can (Trash, volume facts, running apps, Full Disk Access). Everything outside the engine is an interface with a fake.

**Tech Stack:** Flutter 3.47 / Dart 3.13, `ffi` 2.2, `path` 1.9, `yaml` 3.1, `sqlite3` 3.9, Swift for the macOS runner, `flutter_test`.

**Spec:** `docs/superpowers/specs/2026-12-25-disk-cleaner-design.md` (§ numbers below point into it). Look: `docs/design/reference.html`.

## Global Constraints

- macOS 14.0 or later, Apple silicon and Intel; not sandboxed; hardened runtime.
- `lib/engine/**` imports neither `package:flutter`, `dart:ui`, `lib/app` nor `lib/bridge`.
- Bundle identifier `dev.diskcleaner.app` and name "Disk Cleaner" are working values (spec §27); each is set in one place (`macos/Runner/Configs/AppInfo.xcconfig`).
- Sizes are allocated bytes; printed in decimal units with one decimal: `24.5 GB`. Hard links count once; links are never followed; a scan never crosses to another volume.
- "Free space" never includes purgeable space.
- `delete` and `deleteContents` only on classes cache, build, download. `state` and `personal` go to the Trash.
- The Guard is asked when judging, when planning and right before each removal.
- Child processes: argument lists only, never a shell string; every one has a time limit.
- Tests touch no network and no real home folder: temp directories, `FakeDisk`, `FakeProcessRunner`, a fixed clock.
- Green, amber, blue mean T0, T1, T2 and nothing else; the word stands beside the colour. No alarm wording, no cut-off explanations.
- The repository is public: no person's name, folder names or figures from a real Mac in code, tests, fixtures or commits.
- Commit after every task, message ending with `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`.

## Review Focus

1. **The disk is completely full (0 bytes free), which is when people open this app.** Saving the scan or history fails; scanning, planning and removing must still work, with a note that history could not be saved. (Tasks 11, 13)
2. **A temp folder holds a git repository with unpushed work.** It looks like "safe" scratch data; it must not be removed. (Tasks 7, 13)
3. **The app is quit or crashes halfway through a removal.** What was already moved to the Trash must be in History and restorable. (Task 13)
4. **Started from the Dock, the app does not see the terminal's PATH**, so `git` is found but `go` in Homebrew is not. Tools must still be found, and a missing tool must not break a scan. (Task 5)
5. **Names with emoji, quotes, newlines or decomposed accents, and paths that differ only in letter case.** Sizes, "in use" and the Guard must all still match them. (Tasks 2, 6, 7)

## Calls made in this plan

These refine the spec where building needed a decision.

- **Things whose probe comes in stage 2 get explain-only rules now** (`explain.yaml`: Docker's disk, simulators, Homebrew, apps, virtual machines, the Android SDK, local models). Without them Docker's disk file would show up as an "unrecognised large file" that can go to the Trash, with every volume in it.
- **Claude session folders keep their `memory` folder.** Real installations hold saved notes there beside the transcripts.
- **The git check also covers temp folders** (`check_git: true`), not only `state`, `personal` and `unknown`.
- **Subtrees under 1 MB are folded into their parent** after flags (repository below, manifests) are passed up, so millions of folders fit in memory.
- **Go and pnpm caches are removed directly** in stage 1; running the owner's own command comes with the probes in stage 2.
- **"Keep" in stage 1 means "never touch this"** (the never-touch list). Scoped decisions come in stage 2.
- **`**` in rule patterns** is not supported until a rule needs it; the loader rejects it.

Measured before writing (2026-12-25, throwaway script): `getattrlistbulk` through Dart FFI with 8 isolates read a real tree of a few million files about five times faster than `du`; on a small tree the totals matched `du`. The attribute layout in Task 2 is the one that worked.

## File Structure

```
lib/main.dart                        starts the app, wires real implementations
lib/engine/disk/{entry,disk_reader,bulk_disk_reader,fake_disk}.dart
lib/engine/scan/{tree,scanner}.dart
lib/engine/kb/{path_pattern,rule,rule_loader,paths}.dart
lib/engine/platform/{process_runner,platform_services}.dart
lib/engine/guard/{guard,fingerprint}.dart
lib/engine/evidence/{open_files,git_state,usage}.dart
lib/engine/items/{item,recogniser,projects,candidates,special_items}.dart
lib/engine/verdict/judge.dart
lib/engine/plan/{plan,solver}.dart
lib/engine/store/store.dart
lib/engine/execute/{executor,remover,gap}.dart
lib/engine/analysis.dart             the pipeline of §8.3
lib/engine/format.dart               sizes and ages as text
lib/bridge/macos_platform.dart
lib/app/{app,app_model,theme}.dart
lib/app/widgets/{ring,tier_mark,glass_card,sidebar,category_icon}.dart
lib/app/screens/{overview,what_can_go,item_card,plan_screen,run_screen,history,settings}.dart
macos/Runner/PlatformChannel.swift
assets/kb/{android,packages,ai_tools,temp,explain}.yaml
tool/report.dart                     prints an analysis of a home folder; removes nothing
test/engine/…  test/app/…            mirror lib/
```

---

### Task 1: Project scaffold

**Files:**
- Create: Flutter project in the repository root, `Makefile`, `test/engine/boundary_test.dart`, `lib/engine/format.dart`, `test/engine/format_test.dart`
- Modify: `.gitignore`, `macos/Runner/*.entitlements`, `macos/Runner/Configs/AppInfo.xcconfig`, `macos/Runner.xcodeproj` (deployment target), `macos/Runner/AppDelegate.swift`

**Interfaces:**
- Produces: `String formatBytes(int bytes)`, `String formatAge(DateTime then, DateTime now)`; `make check`.

- [ ] **Step 1: Create the project**

Run: `flutter config --enable-macos-desktop && flutter create --empty --platforms=macos --org dev.diskcleaner --project-name disk_cleaner .`
Then `flutter pub add ffi path yaml sqlite3`. Keep the existing `.gitignore` lines and add Flutter's. Declare `assets/kb/` in `pubspec.yaml`.

- [ ] **Step 2: Configure macOS**

`com.apple.security.app-sandbox` = false in both entitlements files; `PRODUCT_NAME = Disk Cleaner`, `PRODUCT_BUNDLE_IDENTIFIER = dev.diskcleaner.app`; deployment target 14.0; window 1400×900, minimum 1100×720; `applicationShouldTerminateAfterLastWindowClosed` returns true (the menu bar arrives in stage 4).

- [ ] **Step 3: Write the failing tests**

```dart
test('engine imports no Flutter, app or bridge code', () {
  final bad = RegExp(r'''import\s+['"](package:flutter/|dart:ui|.*(/app/|/bridge/))''');
  for (final f in Directory('lib/engine').listSync(recursive: true).whereType<File>()) {
    expect(bad.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
  }
});
test('bytes', () {
  expect(formatBytes(24500000000), '24.5 GB');
  expect(formatBytes(999), '999 B');
  expect(formatBytes(1500000), '1.5 MB');
  expect(formatBytes(2000000000000), '2.0 TB');
});
test('ages', () {
  final now = DateTime(2026, 6, 30);
  expect(formatAge(DateTime(2026, 6, 28), now), '2 days ago');
  expect(formatAge(DateTime(2026, 6, 30), now), 'today');
  expect(formatAge(DateTime(2026, 2, 1), now), '5 months ago');
});
```

- [ ] **Step 4: Implement `format.dart`** — months are 30 days, rounded; from 60 days on use months, from 730 on years.

- [ ] **Step 5: `Makefile`** — `check` runs `flutter analyze` and `flutter test` at the same time and fails if either fails; `run` is `flutter run -d macos`; `build` is `flutter build macos`.

- [ ] **Step 6: Verify** — `make check` passes; `flutter build macos --debug` ends with "Built build/macos/Build/Products/Debug/Disk Cleaner.app".

- [ ] **Step 7: Commit** — "Scaffold the macOS app"

---

### Task 2: Disk reader

**Files:**
- Create: `lib/engine/disk/entry.dart`, `disk_reader.dart`, `bulk_disk_reader.dart`, `fake_disk.dart`
- Test: `test/engine/disk/bulk_disk_reader_test.dart`, `fake_disk_test.dart`

**Interfaces:**
- Produces:

```dart
enum EntryType { file, dir, link, other }
class DiskEntry { final String name; final EntryType type; final int allocated, logical, inode, linkCount, device, owner; final DateTime modified; final bool dataless; }
class DirListing { final List<DiskEntry> entries; final bool readable; }
abstract interface class DiskReader {
  DirListing list(String dir);        // readable: false when it cannot be opened; never throws
  DiskEntry? stat(String path);       // null when missing; does not follow a link
}
class FakeDisk implements DiskReader {
  void dir(String path, {DateTime? modified, bool readable = true, int device = 1});
  void file(String path, int bytes, {DateTime? modified, int? inode, int owner = 501});
  void link(String path, String target);
  void remove(String path);
}
```
`FakeDisk` creates missing parents and has a default `modified` of 2026-01-01.

- [ ] **Step 1: Write the failing tests** (real temp directory)

```dart
test('sizes equal du, with sparse files, hard links and odd names', () {
  // 3 MB file; a 50 MB sparse file made with truncate after writing 1 byte; a hard link to the
  // first; a symlink to '/'; names: 'emoji 🎬', "it's", 'line\nbreak', 'e\u0301cole'
  final total = sumTree(BulkDiskReader(), dir.path);   // test helper; counts an inode once
  final du = int.parse(Process.runSync('du', ['-skx', dir.path]).stdout.toString().split('\t').first);
  expect(total ~/ 1024, closeTo(du, 64));
});
test('a name read from the disk opens the same file', () { /* every listed name: stat(join(dir, name)) != null */ });
test('a link is a link', () => expect(reader.stat(linkPath)!.type, EntryType.link));
test('an unreadable folder says so', () { /* chmod 000 */ expect(reader.list(p).readable, isFalse); });
test('5,000 entries in one folder are all listed once', () {/* names set length 5000 */});
```

- [ ] **Step 2: Run** `flutter test test/engine/disk` — FAIL (no such class).

- [ ] **Step 3: Implement `BulkDiskReader`** with `dart:ffi` on `DynamicLibrary.process()`. The layout is fixed by this block:

```
open(path, O_RDONLY|O_NOFOLLOW|O_DIRECTORY|O_CLOEXEC); buffer 256 KiB; loop getattrlistbulk until 0
attrlist: bitmapcount 5; commonattr RETURNED_ATTRS 0x80000000 | ERROR 0x20000000 | NAME 0x1 | DEVID 0x2
  | OBJTYPE 0x8 | MODTIME 0x400 | OWNERID 0x8000 | FLAGS 0x40000 | FILEID 0x2000000
  fileattr LINKCOUNT 0x1 | TOTALSIZE 0x2 | ALLOCSIZE 0x4; vol, dir, fork 0
entry: u32 length; attribute_set_t (5×u32: common at +0, file at +12); then, each only if its bit is
  returned, unaligned: error u32; name {i32 offset from this field, u32 length incl. NUL}; dev i32;
  type u32 (1 file, 2 dir, 5 link); mtime i64 s + i64 ns; uid u32; flags u32; inode u64;
  linkcount u32; total i64; alloc i64
dataless: flags & 0x40000000 (SF_DATALESS)
```
`stat` uses `getattrlist` with `FSOPT_NOFOLLOW` (0x1), the same attributes without ERROR, and the same parser. If the first bulk call on a folder fails with ENOTSUP, fall back to `dart:io` listing with `stat` per entry.

- [ ] **Step 4: Run** `flutter test test/engine/disk` — PASS. **Step 5: Commit** — "Read folders with allocated sizes"

---

### Task 3: Scanner and tree

**Files:**
- Create: `lib/engine/scan/tree.dart`, `scanner.dart`
- Test: `test/engine/scan/scanner_test.dart`

**Interfaces:**
- Consumes: `DiskReader`.
- Produces:

```dart
class BigFile { final String name; final int bytes; final DateTime modified; }       // ≥ 1 MB
class DirNode {
  final String name; final DirNode? parent; final List<DirNode> children;
  int bytes, fileCount; DateTime modified, newest;   // newest: newest change in the subtree
  bool readable, repoBelow;                          // repoBelow: a .git here or below
  Set<String> markers; List<BigFile> bigFiles; String get path;
}
class ScanResult { final DateTime started, finished; final List<DirNode> roots; final List<String> unreadable; DirNode? find(String path); }
class CancelToken { bool get cancelled; void cancel(); }
class ScanCancelled implements Exception {}
class ScanProgress { final int folders; final String current; }
class Scanner {
  Scanner(DiskReader Function() reader, {int isolates = 8});   // 0: run inline, for tests
  Future<ScanResult> scan(List<String> roots, {void Function(ScanProgress)? onProgress, CancelToken? cancel});
}
const markerNames = {'.git','package.json','Cargo.toml','pom.xml','Podfile','pyvenv.cfg','pyproject.toml',
  'build.gradle','build.gradle.kts','pubspec.yaml','go.mod','composer.json','Gemfile','CACHEDIR.TAG'};
List<String> scanRoots(String home);   // §10.2 order, without other users' homes
```
Any `*.tf` adds marker `*.tf`, any `*.py` adds `*.py`. A cancelled scan throws `ScanCancelled`.

- [ ] **Step 1: Write the failing tests** (`isolates: 0`, `FakeDisk`)

```dart
test('totals go up the tree', …);                       // /r/a 5 MB + /r/a/b 7 MB → /r/a 12 MB
test('a hard link counts once across folders', …);      // same inode, linkCount 2 → counted once
test('does not enter another volume', …);               // dir with device 2 under device 1 → absent
test('does not follow links', …);
test('an unreadable folder is reported, not empty', …); // unreadable == ['/r/x'], node.readable false
test('folds what is under 1 MB, keeps its flags', …);   // small repo gone from children, parent.repoBelow true, bytes kept
test('newest comes from deep inside', …);
test('cancel stops the scan', …);                       // throwsA(isA<ScanCancelled>())
test('nested roots are not counted twice', …);          // roots /r and /r/a → /r/a only inside /r
test('4 isolates give the same tree as inline', …);     // real temp dir of 2,000 files
```

- [ ] **Step 2: Implement.** Workers get batches of folder paths and walk up to 400 folders depth-first before handing the rest back; the coordinator merges, resolves hard links by (device, inode), then computes totals, flags and folding bottom-up. Progress at most every 100 ms.

- [ ] **Step 3: Verify** `flutter test test/engine/scan` — PASS. **Step 4: Commit** — "Scan folders into a tree"

---

### Task 4: Rules: patterns, model, loader

**Files:**
- Create: `lib/engine/kb/path_pattern.dart`, `rule.dart`, `rule_loader.dart`; `lib/engine/items/item.dart`
- Test: `test/engine/kb/path_pattern_test.dart`, `rule_loader_test.dart`

**Interfaces:**
- Produces:

```dart
enum ItemClass { cache, build, download, state, personal, system, unknown }
enum Tier { t0, t1, t2, notOffered }
enum Method { delete, deleteContents, trash, emptyTrash, none }
class PathMatch { final DirNode node; final Map<String, String> names; }
class PathPattern { PathPattern(String pattern); int get literalLength; Iterable<PathMatch> matches(ScanResult scan); }
class TierRule { final Tier base; final Map<Tier, TierWhen> when; }
class TierWhen { final int? unusedDays, unchangedHours; final bool ownedByUser; }
class ActionSpec { final String id, label; final Method method; final List<String> paths; final List<String> keep; }
class RestoreInfo { final String text; final int minutes; final bool dataLost; }
class HeldBy { final List<String> lockFiles; final String? processName, argsContain; final bool ownerRunning; }
class Rule { final String id, title, category, ownerId, ownerName, what, consequence; final ItemClass cls;
  final PathPattern pattern; final List<String> also; final bool groupAll, checkGit; final RestoreInfo restore;
  final HeldBy held; final List<ActionSpec> actions; final TierRule tier; final int minBytes; final String? contains; }
class RuleError implements Exception { final String file, ruleId, message; }
class RuleSet { final String version; final List<Rule> rules; }
RuleSet loadRules(Map<String, String> yamlByFile, Map<String, String> variables);   // throws RuleError(file, ruleId, message)
```
Patterns: `~` and `$NAME` come from `variables` (`~`, `$TMP`, `$CACHE`, `$GOMODCACHE`, `$GOCACHE`, `$PNPM_STORE`); inside a segment `*` is any text; `{x}` captures.

- [ ] **Step 1: Write the failing tests**

```dart
test('captures a name', …);          // '/h/.android/avd/{name}.avd' on phone.avd → {'name': 'phone'}
test('star stays in one segment', …);
test('rejects delete on state', () => expect(() => load(stateWithDelete), throwsA(isA<RuleError>())));
test('rejects **', …); test('rejects an unknown category', …); test('rejects two rules with one id', …);
test('rejects T0 on state', …);
test('fills {name} into title and what', …);
test('a pattern whose variable is empty matches nothing', …);
```

- [ ] **Step 2: Implement**; categories are the fixed list of §11.5, in a const. **Step 3: Verify** `flutter test test/engine/kb` — PASS. **Step 4: Commit** — "Load the knowledge base"

---

### Task 5: Processes, paths and the rule files

**Files:**
- Create: `lib/engine/platform/process_runner.dart`, `lib/engine/kb/paths.dart`, `assets/kb/*.yaml`
- Test: `test/engine/platform/process_runner_test.dart`, `test/engine/kb/paths_test.dart`, `rules_android_test.dart`, `rules_packages_test.dart`, `rules_ai_tools_test.dart`, `rules_temp_test.dart`, `rules_explain_test.dart`

**Interfaces:**
- Produces:

```dart
class RunResult { final int exitCode; final String stdout, stderr; final bool timedOut, missing; bool get ok; }
abstract interface class ProcessRunner { Future<RunResult> run(String tool, List<String> args, {String? cwd, Duration limit = const Duration(seconds: 10)}); }
class SystemProcessRunner implements ProcessRunner {}      // LC_ALL=en_US.UTF-8; kills on time-out
class FakeProcessRunner implements ProcessRunner { void on(String tool, List<String> args, RunResult r); List<String> calls; }
class UserPaths { final String home, temp, cache; final int uid; Map<String, String> variables; }
Future<UserPaths> resolveUserPaths(ProcessRunner run, Map<String, String> env);
```
Tools are looked up in: `/usr/bin`, `/bin`, `/usr/sbin`, `/opt/homebrew/bin`, `/usr/local/bin`, `~/go/bin`, `~/.cargo/bin`, then `PATH`. A tool that is not found gives `missing: true`, never an exception.

- [ ] **Step 1: Write the failing runner and path tests**

```dart
test('finds a tool outside PATH', …);              // extra search dir holding a script, PATH empty
test('a missing tool is a result, not an error', …);
test('a slow tool is killed at the limit', …);     // sleep 5, limit 200 ms → timedOut, under 1 s
test('without go, the module cache is ~/go/pkg/mod', …);
test('/var/folders becomes /private/var/folders', …);
```

- [ ] **Step 2: Implement both.**

- [ ] **Step 3: Write one failing test per rule file**: a `FakeDisk` tree, the item ids and paths each rule must match, and what it must not. The must-nots that matter:

| Rule | Must not match or remove |
|---|---|
| `ai.claude.sessions` | the `memory` folder inside a project folder |
| `user.cache` | a `~/.cache` folder without `CACHEDIR.TAG` that is not `pip`, `uv`, `go-build`, `gh` |
| `caches` for JetBrains | `LocalHistory` at any depth of 3 |
| `ai.codex` | `~/.codex/auth.json`, `config.toml`, `memories*` |
| `tmp.private` | an entry not owned by the user |

- [ ] **Step 4: Write the YAML files.** Values not in the table are §11.2's; texts are one plain sentence each.

| File | Rules |
|---|---|
| `android.yaml` | `android.avd` exactly as §11.1, wipe paths `userdata-qemu.img*`, `snapshots`, `cache.img*` |
| `packages.yaml` | `sim.caches`, `gradle.caches`, `maven.repo`, `npm.cache`, `pnpm.store`, `yarn.cache`, `bun.cache`, `pip.cache`, `uv.cache`, `poetry.cache`, `go.modcache`, `go.buildcache`, `cargo.registry`, `cocoapods.cache`, `composer.cache`, `pub.cache`, `user.cache` |
| `ai_tools.yaml` | `ai.claude.scratch`: `/private/tmp/claude-*/s/{session}` and `/private/tmp/claude-*/{project}/{session}`, cache, T0 when unchanged 24 h, else not offered, `check_git`. `ai.claude.sessions`: `~/.claude*/projects/{project}`, state, trash its entries, keep `memory`, T1 when unused 90 d. `ai.codex.sessions`: `~/.codex/sessions/{year}/{month}`, state, trash, T1 when unused 90 d. `ai.codex.history`: `~/.codex/*.sqlite*`, explain only. `ai.cursor.cache`: `~/Library/Application Support/Cursor/{Cache,CachedData,Code Cache,GPUCache}` |
| `temp.yaml` | `tmp.private`: `/private/tmp/{name}` and `$TMP/{name}`, cache, T0 when owned by the user and unchanged 24 h, else not offered, `check_git`. `tmp.usercache`: `$CACHE/{name}`, T0, `owner_running`. `crash.reports`: `~/Library/Logs/DiagnosticReports`, `/cores/{name}` |
| `explain.yaml` | method `none`: `~/Library/Containers/com.docker.docker`, `~/.orbstack`, `~/Library/Group Containers/*dev.orbstack*`, `~/.colima`, `~/.lima`, `~/Library/Developer/CoreSimulator/Devices`, `/opt/homebrew`, `/usr/local/Homebrew`, `/Applications/{app}.app`, `~/Applications/{app}.app`, `~/Library/Android/sdk`, `~/Library/Application Support/Claude/vm_bundles`, `~/Parallels/{name}.pvm`, `~/VirtualBox VMs/{name}`, `~/Library/Containers/com.utmapp.UTM`, `~/.ollama/models`, `~/.lmstudio`, `~/.cache/huggingface`, `~/.rustup`, `~/.nvm`, `~/.pyenv`. Consequence text ends: "Disk Cleaner will be able to clean this in a later version." |

- [ ] **Step 5: Verify** `flutter test test/engine/kb test/engine/platform` — PASS. **Step 6: Commit** — "Add the first rules"

---

### Task 6: Guard

**Files:**
- Create: `lib/engine/guard/guard.dart`, `fingerprint.dart`
- Test: `test/engine/guard/guard_test.dart`, `fingerprint_test.dart`

**Interfaces:**
- Consumes: `UserPaths`, `DiskReader`.
- Produces:

```dart
class GuardDecision { final bool allowed; final String reason; }
class Guard {
  Guard(UserPaths paths, {required String appData, List<String> neverTouch = const []});
  GuardDecision check(String path, Method method);  // text only: no disk access
  bool isContainer(String path);      // may never be removed as a whole
  bool isPersonalArea(String path);   // inside Documents, Desktop, Pictures, Movies, Music
  bool isCloud(String path);          // iCloud Drive (~/Library/Mobile Documents), ~/Library/CloudStorage
}
class Fingerprint { final EntryType type; final int inode, device, bytes; final DateTime modified;
  static Fingerprint? of(DiskReader r, String path, int bytes);
  String? changedSince(Fingerprint now); }  // null: unchanged; else the reason. Folder: only growth over 10%
```

- [ ] **Step 1: Write the failing tests** as two tables, `/h` as home:

Refused: `/`, `/System/Library/x`, `/usr/bin/git`, `/etc/hosts`, `/Library/Caches/x`, `/opt/homebrew/Cellar/x`, `/private/var/log/x`, `/Volumes/Disk`, `/Users/other/x`, `/h`, `/h/Library`, `/h/Library/Caches`, `/h/Library/Application Support`, `/h/Documents`, `/h/DOCUMENTS`, `/h/Pictures/Photos Library.photoslibrary`, `/h/Pictures/Photos Library.photoslibrary/originals/1.heic`, `/h/Library/Mail/V10`, `/h/Library/Messages/chat.db`, `/h/.ssh`, `/h/.ssh/id_x`, `/h/.gnupg/x`, `/h/.aws/x`, `/h/.kube/x`, `/h/.config`, `/h/Library/Keychains/x`, `/h/Library/Group Containers/2BUA8C4S2C.com.1password/x`, `/h/.zshrc`, `/h/code/../.ssh/id_x`, `h/relative`, the app's data folder, a never-touch path, its parent and its child, `/h/Library/Mobile Documents/a/b` with `trash`.

Allowed: `/h/code/app/node_modules`, `/h/Documents/code/app/node_modules`, `/h/Downloads/x.dmg`, `/h/Library/Caches/com.example`, `/h/.android/avd/phone.avd`, `/private/tmp/x`, `$TMP/x`, `/h/.config/tool/cache`, `/h/Library/Mobile Documents/a/node_modules` with `delete`.

```dart
test('emptyTrash is allowed on Trash folders and nothing else', …);  // /h/.Trash, /Volumes/D/.Trashes/501
test('letter case and accent form do not matter', …);                // '/h/documents', never-touch 'École' as e + U+0301
test('a grown folder is a change, a shrunk one is not', …);          // 100→111 MB changed; 100→50 null
test('another inode is a change', …);
```

- [ ] **Step 2: Implement.** Normalise first (absolute, `..` resolved, lower-cased, accents composed); a path is refused if it is in the never list, inside a fully protected entry, or an ancestor of any listed entry; then it must be inside a removable root (§16.1). Dart has no Unicode normaliser: compose the Latin letters with combining marks U+0300 to U+0327 from a const table.

- [ ] **Step 3: Verify** `flutter test test/engine/guard` — PASS. **Step 4: Commit** — "Guard what may be removed"

---

### Task 7: Evidence: open files, git, last use

**Files:**
- Create: `lib/engine/evidence/open_files.dart`, `git_state.dart`, `usage.dart`
- Test: `test/engine/evidence/*_test.dart`

**Interfaces:**
- Consumes: `ProcessRunner`, `DirNode`, `Rule`.
- Produces:

```dart
class RunningProcess { final int pid; final String name, args; }
class OpenFiles {
  static Future<OpenFiles> snapshot(ProcessRunner run);     // lsof -nP -F pcn, limit 30 s; ps -axo pid=,command=
  final bool complete;                                      // false when lsof failed or timed out
  String? holderOf(String path);                            // process name with path or anything below it open
  bool processMatches(String nameGlob, String? argsContain);
}
class GitState { final bool clean; final String reason; }   // e.g. '2 branches not pushed'
Future<GitState> gitState(ProcessRunner run, String repo);  // §12.4; any failure or time-out: not clean
Future<List<String>> findRepos(DiskReader r, String path, {int maxDepth = 8});
Future<Set<String>> ignoredByGit(ProcessRunner run, String repo, List<String> paths);  // git check-ignore --stdin -z
class RunningApp { final String bundleId, name; }
bool ownerRunning(String entryName, List<RunningApp> apps); // equals or starts with the bundle id + '.', or equals the name
```

- [ ] **Step 1: Write the failing tests**

```dart
test('a file open deep inside holds the folder', …);        // '/a/b/c.db' open → holderOf('/a') == 'postgres'
test('/a/bc open does not hold /a/b', …);
test('a name with a newline or emoji is still found', …);   // lsof prints \n and, without UTF-8, \xf0…: decode both
test('lsof missing: complete is false', …);
```
Git tests use real repositories in a temp directory (clone of a local bare one), global config off (`GIT_CONFIG_GLOBAL=/dev/null`): clean and pushed → clean; modified file, untracked file, stash, unpushed commit, branch without upstream, no remote, each → not clean with its reason; a time-out → not clean.

- [ ] **Step 2: Implement.** `git` runs with `GIT_OPTIONAL_LOCKS=0` so a check changes nothing in the repository.

- [ ] **Step 3: Verify** `flutter test test/engine/evidence` — PASS. **Step 4: Commit** — "Collect evidence"

---

### Task 8: Recogniser: rules, projects, caches, Trash

**Files:**
- Create: `lib/engine/items/recogniser.dart`, `projects.dart`, `special_items.dart`
- Modify: `lib/engine/items/item.dart`
- Test: `test/engine/items/recogniser_test.dart`, `projects_test.dart`, `special_items_test.dart`

**Interfaces:**
- Consumes: Tasks 3 to 7.
- Produces:

```dart
class Evidence { final String fact, source; }
class ItemAction { final String id, label; final Method method; final List<String> paths, keep; final int bytes; }
class Item { final String id, ruleId, title, category, ownerName, what, consequence; final ItemClass cls;
  final List<String> paths; final int bytes; final List<ItemAction> actions; final RestoreInfo restore;
  final DateTime? lastUsed; final TierRule tier; final HeldBy held; final bool candidate, checkGit, ownedByUser;
  final String? ownerRunningName; final List<Evidence> evidence; }
class RecogniserInput { final ScanResult scan; final RuleSet rules; final DiskReader disk; final Guard guard;
  final List<RunningApp> apps; final ProcessRunner run; final DateTime now; final UserPaths paths; }
Future<List<Item>> recognise(RecogniserInput input);   // biggest first; no two items share bytes
```
Item id: rule id + ':' + first path with home as `~` (`npm.cache:~/.npm/_cacache`). Action paths are absolute and already expanded; `.` is the item itself; `../x` is resolved.

- [ ] **Step 1: Write the failing tests**

```dart
test('the emulator is one item with two actions', …);     // 4 files + .ini; wipe < delete bytes; both trash
test('the deeper rule takes its bytes from the outer', …);// ~/Library/Caches/pip 2 GB: in Package manager caches only
test('sum of items never exceeds the tree', …);
test('kept entries are not in the action or its bytes', …);// Claude project: memory/ excluded from paths and bytes
test('one build item per project', …);                    // node_modules + .next → '«shop»: dependencies and build output'
test('a tracked vendor folder is not build output', …);
test('without git, dist and vendor are not offered', …);  // git missing → skipped; node_modules stays
test('nested node_modules and .app contents are skipped', …);
test('idle comes from entries, .git/HEAD and .git/index', …);
test('the rest of a project is explain-only and personal', …);
test('one cache item per owner, noting a running owner', …);
test('the Trash without access has no action and says why', …);
test('an empty rule match gives no item', …);
```

- [ ] **Step 2: Implement.** Order: rule matches and project folders by `literalLength` of the matched path, longest first; each claims its subtree's unclaimed bytes. Projects: a folder with `.git` or a manifest marker, marker table §11.3; ask `ignoredByGit` once per repository. Restore command by manifest: `package.json` → `npm install`, `Cargo.toml` → `cargo build`, `pom.xml` → `mvn install`, `Podfile` → `pod install`, Gradle → `./gradlew build`, `pubspec.yaml` → `flutter pub get`, `.tf` → `terraform init`, Python → "create the environment again". Trash: `~/.Trash` and `/Volumes/*/.Trashes/{uid}`, T1, `emptyTrash`. App caches and logs: entries of `~/Library/Caches` and `~/Library/Logs` nothing else claimed; items under 1 MB are summed into "Small caches".

- [ ] **Step 3: Verify** `flutter test test/engine/items` — PASS. **Step 4: Commit** — "Turn paths into things"

---

### Task 9: Candidates

**Files:**
- Create: `lib/engine/items/candidates.dart`
- Test: `test/engine/items/candidates_test.dart`

**Interfaces:**
- Consumes: `ScanResult`, the claimed paths, `Guard.isContainer`, `isPersonalArea`, `isCloud`.
- Produces: `List<Item> findCandidates(ScanResult scan, Map<DirNode, int> unclaimed, Guard guard, {int minBytes = 500000000})`, called at the end of `recognise`.

- [ ] **Step 1: Write the failing tests** (§11.6)

```dart
test('goes down to the folder that holds the bytes', …);  // ~/lab/out/frames has 90% → frames, not lab
test('stops when no child holds 80%', …);
test('a folder with a repository below is never one', …); // even folded: repoBelow
test('a large file is one', …);                           // 1.2 GB film in ~/Downloads
test('inside Documents it is personal', …);
test('inside iCloud it is explain-only', …);
test('outside the removable roots it is explain-only', …);// /Library/Big
test('claimed bytes do not count', …);
```
Text without AI: what = "Not identified yet.", consequence = "Unknown. Look inside before you decide.", category "Unrecognised".

- [ ] **Step 2: Implement; Step 3: Verify** — PASS. **Step 4: Commit** — "Find what no rule knows"

---

### Task 10: Judge and plan

**Files:**
- Create: `lib/engine/verdict/judge.dart`, `lib/engine/plan/plan.dart`, `solver.dart`
- Test: `test/engine/verdict/judge_test.dart`, `test/engine/plan/solver_test.dart`

**Interfaces:**
- Produces:

```dart
class Verdict { final Tier tier; final String reason; }
class JudgedItem { final Item item; final Verdict verdict; }
Verdict judge(Item item, Guard guard, OpenFiles open, DateTime now);
class PlanRow { final JudgedItem item; final ItemAction action; bool selected; final Map<String, Fingerprint> prints;
  bool get undoable; bool get freesAtOnce; }           // undoable: trash; freesAtOnce: everything but trash
class Plan { final int goal; final List<PlanRow> rows; bool emptyAtEnd;
  int get selectedBytes, atOnceBytes, afterTrashBytes, shortBy; List<PlanRow> get needSecondConfirm; }
double painPerGb(JudgedItem i, ItemAction a, DateTime now);
Plan makePlan(List<JudgedItem> items, int goal, DiskReader disk, DateTime now);   // goal 0: every T0, nothing else
int defaultTarget(int diskBytes);                                                  // 15%, rounded to 10 GB
```

- [ ] **Step 1: Write the failing judge table** (§13.3), one row each: protected path; held by an open file ("in use by postgres"); lock file present; explain-only; T0 rule; T0 rule with the owner running → T2 "quit Example first"; T0 condition not met with base `notOffered` ("changed in the last 24 hours"); `state` unused 91 days → T1, 89 days → T2, unknown → T2; candidate → T2 "not identified"; open-files snapshot incomplete → T0 and T1 become T2 "could not check whether it is in use".

- [ ] **Step 2: Write the failing solver tests**

```dart
test('takes T0 biggest first and stops at the goal', …);
test('then T1 by pain per GB', …);          // unused build 4 GB before state 4 GB
test('never ticks T2 and reports the gap', …);
test('one action per item, the smaller first', …);
test('pain numbers', () {                   // §15.2: state 20 × over limit 1 × data lost 5 / 4 GB
  expect(painPerGb(tabletItem, wipe4gb, now), closeTo(25, .01)); });
test('splits at once and after Trash', …);
test('second confirmation', …);             // emptyTrash always; state, personal and unknown rows when emptyAtEnd; not T0
test('target', () => expect(defaultTarget(494000000000), 70000000000));
```

- [ ] **Step 3: Implement both; Step 4: Verify** `flutter test test/engine/verdict test/engine/plan` — PASS. **Step 5: Commit** — "Judge items and solve the goal"

---

### Task 11: Store

**Files:**
- Create: `lib/engine/store/store.dart`
- Test: `test/engine/store/store_test.dart`

**Interfaces:**
- Produces:

```dart
class HistoryEntry { final int? id; final DateTime time; final String title, reason, method; final List<String> paths;
  final int expected, freed; final Map<String, String> trashed; final String? error; final bool restored; }
class Settings { int? targetBytes; int staleDays = 90; int candidateBytes = 500000000; List<String> neverTouch = []; }
class Store {
  Store.open(String folder);  Store.memory();
  bool saveScan(ScanResult scan, List<JudgedItem> items, int used, int free);   // dirs ≥ 10 MB; keeps 30 scans
  int? addHistory(HistoryEntry e);  bool updateHistory(int id, HistoryEntry e);
  List<HistoryEntry> history();  Settings loadSettings();  bool saveSettings(Settings s);
  String? lastProblem;      // set when a write fails; writes return false or null and never throw
}
```

- [ ] **Step 1: Write the failing tests** — round trips of every type; the 31st scan drops the first; `trashed` map survives; **a full disk**: a database limited with `PRAGMA max_page_count` returns `false`, sets `lastProblem`, throws nothing, and reads still work; a damaged database file is renamed to `*.damaged` and a new one is opened.

- [ ] **Step 2: Implement** with `package:sqlite3`, `user_version` 1, WAL off (it needs extra space). **Step 3: Verify** — PASS. **Step 4: Commit** — "Keep scans, history and settings"

---

### Task 12: macOS bridge

**Files:**
- Create: `lib/engine/platform/platform_services.dart`, `lib/bridge/macos_platform.dart`, `macos/Runner/PlatformChannel.swift`
- Test: `test/bridge/macos_platform_test.dart`, `integration_test/platform_test.dart`

**Interfaces:**
- Produces:

```dart
class VolumeFacts { final int total, free, purgeable; }
class TrashResult { final String? location; final String? error; }
abstract interface class PlatformServices {
  Future<TrashResult> trash(String path);  Future<String?> restore(String trashed, String original); // error or null
  Future<VolumeFacts> volumeFacts(String path);  Future<List<RunningApp>> runningApps();
  Future<bool> fullDiskAccess();  Future<void> openFullDiskAccessSettings();  Future<void> reveal(String path);
}
class FakePlatform implements PlatformServices {}   // moves files between real temp folders; free space is settable
```

- [ ] **Step 1: Write the failing tests** — unit: each method sends the right name and arguments on channel `disk_cleaner/platform` and maps an error to a result. Integration (runs in the app, own temp files only): trash returns a location that exists; restore puts it back; restore onto an existing path returns an error and overwrites nothing; `free` > 0 and `purgeable` ≥ 0.

- [ ] **Step 2: Implement in Swift**: `FileManager.trashItem(at:resultingItemURL:)`; `moveItem`; `volumeAvailableCapacity`, `volumeAvailableCapacityForImportantUsage` (purgeable = the difference, at least 0); `NSWorkspace.shared.runningApplications`; Full Disk Access = `/Library/Application Support/com.apple.TCC/TCC.db` opens for reading; settings URL `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`; `activateFileViewerSelecting`. File work off the main thread.

- [ ] **Step 3: Verify** `flutter test test/bridge` and `flutter test integration_test -d macos` — PASS. Then by hand: Finder's Put Back on an item trashed this way; note the result in spec §25, point 3. **Step 4: Commit** — "Talk to macOS"

---

### Task 13: Executor and verification

**Files:**
- Create: `lib/engine/execute/remover.dart`, `executor.dart`, `gap.dart`
- Test: `test/engine/execute/remover_test.dart`, `executor_test.dart`, `gap_test.dart`

**Interfaces:**
- Consumes: `Plan`, `Guard`, `Fingerprint`, `OpenFiles`, `gitState`, `findRepos`, `PlatformServices`, `Store`.
- Produces:

```dart
class RemoveOutcome { final int removed; final List<String> failed; }
RemoveOutcome removeTree(String path, {bool contentsOnly = false, List<String> keep = const []});  // top-level, for Isolate.run
class RowResult { final PlanRow row; final int expected, freed; final String? skipped, error; }
class RunReport { final int freeBefore, freeAfter; final List<RowResult> rows; final bool dryRun; final String? historyProblem; final String? gap; }
class Executor { Future<RunReport> run(Plan plan, {bool dryRun = false, void Function(int done, int total, String title)? onProgress}); }
String? explainGap({required int expected, required int measured, required int inTrash, required bool emptied, required int snapshots, required int purgeableGrowth});
```

- [ ] **Step 1: Write the failing remover tests** (real temp directory): a link inside is removed, its target outside stays; read-only folders and files (Go module cache) are removed; `keep` stays, also nested; contents only leaves the folder; one unremovable file does not stop the rest and is listed.

- [ ] **Step 2: Write the failing executor tests**

```dart
test('a folder swapped for a link after planning is refused', …);
test('a parent that became a link out of the root is refused', …);
test('grown by more than 10% is skipped: changed since the plan', …);
test('opened after planning is skipped', …);
test('a temp folder with an unpushed repository is skipped', …);   // checkGit item, class cache
test('a state item holding an unpushed repository is skipped', …);
test('vanished paths are done, with 0 freed', …);
test('a failure does not stop the run', …);
test('dry run gives the same rows and touches nothing', …);        // tree listing before == after
test('order: T0, T1, T2, biggest first', …);
test('history is written after each path, not at the end', …);     // platform throws on row 3: rows 1, 2 in history with locations
test('a store that cannot write does not stop the run', …);        // historyProblem is set
test('empty at the end removes only what this run trashed', …);
test('unselected rows are never touched', …);
test('emptying the Trash removes its entries, keeps the folder, touches nothing else', …);
```

- [ ] **Step 3: Implement.** Before each row, in this order: Guard on every path and on the path with its parent's links resolved; same device; fingerprint (re-size folders in an isolate); `holderOf` on a fresh snapshot (one per run, renewed when older than 20 s); repositories below for `state`, `personal`, `unknown` or `checkGit`. History row is added before a trash action and updated after each path. `freed` = free space after − before, at least 0.

- [ ] **Step 4: Write and pass the gap tests**: silent when measured ≥ 90% of expected or within 1 GB; otherwise the first that applies: "N GB is in the Trash and is freed when you empty it."; "N local snapshots made before this run may still hold the space."; "macOS counts N GB as space it will free by itself."; "Some files shared their data with copies elsewhere, so removing them freed less." Snapshot count from `tmutil listlocalsnapshots /`.

- [ ] **Step 5: Verify** `flutter test test/engine/execute` — PASS. **Step 6: Commit** — "Remove what was approved, and check it"

---

### Task 14: The pipeline and a report tool

**Files:**
- Create: `lib/engine/analysis.dart`, `tool/report.dart`
- Test: `test/engine/analysis_test.dart`

**Interfaces:**
- Produces:

```dart
class CategoryRow { final String name, line; final int bytes; final Map<Tier, int> canGo; }
class TreeRow { final String path, name; final int bytes; final String? itemId; final Tier? tier; final List<TreeRow> children; } // ≥ 500 MB
class AnalysisInput { /* UserPaths, Settings, VolumeFacts, List<RunningApp>, rule texts, bool fullDiskAccess */ }
class Analysis { final DateTime finished; final VolumeFacts volume; final List<JudgedItem> items; final List<CategoryRow> categories;
  final List<TreeRow> tree; final int unreadBytes; final List<String> unreadable; Map<Tier, int> get totals; }
Future<Analysis> analyse(AnalysisInput input, {void Function(ScanProgress)? onProgress, CancelToken? cancel});  // runs in its own isolate
```
`line` templates by category, from the largest fact: "20.0 GB can go safely", "1 not used for 120 days", "in use by Docker Desktop", else the biggest item's `what`.

- [ ] **Step 1: Write the failing test** — one `FakeDisk` home with an emulator, an idle and an active project, npm's cache, Docker's disk file, a 2 GB unknown folder and `~/.ssh`: exact tiers per item; Docker not offered; `~/.ssh` in no item; `totals` equal the sum over items; `unreadBytes` = used − everything counted, never negative; category bytes add up.

- [ ] **Step 2: Implement. `tool/report.dart`** prints categories, items with tier and reason, and a plan for `--free 40`, using `BulkDiskReader` and `df` for free space. It has no removal code.

- [ ] **Step 3: Verify** tests PASS; then `dart run tool/report.dart --free 40` on the real home. Read every T0 and T1 row by eye; fix rules that are wrong, adding a test for each. Do not commit the output. **Step 4: Commit** — "Run the whole analysis"

---

### Task 15: Theme, shell and app model

**Files:**
- Create: `lib/app/app.dart`, `app_model.dart`, `theme.dart`, `widgets/*.dart`
- Modify: `lib/main.dart`
- Test: `test/app/app_model_test.dart`, `shell_test.dart`

**Interfaces:**
- Produces:

```dart
enum Screen { overview, whatCanGo, plan, history, settings }
class AppModel extends ChangeNotifier {   // takes PlatformServices, Store, an analyse function and an Executor factory
  Screen screen; Analysis? analysis; ScanProgress? scanning; Plan? plan; RunReport? report; bool removing; String? problem;
  int get target; int get goal;           // goal: target − free, at least 0
  Future<void> scan(); void cancelScan(); void prepare(int goal); void toggle(PlanRow r, bool on); void addToPlan(JudgedItem i, ItemAction a);
  Future<void> confirm({bool dryRun}); Future<void> neverTouch(String path); Future<String?> restore(HistoryEntry e, String trashed);
}
```
Theme values from `docs/design/reference.html`: window gradient `#1A1538` → `#2B1F63` → `#3A2580`; text `#FFFFFF`, muted `#B6AEDD`; card white 7%, border white 12%; button gradient `#7A55F5` → `#B044D8`; accent `#8B6CFF`; T0 `#34D399`, T1 `#FBBF24`, T2 `#60A5FA`; radii 10, 14, 20; system font.

- [ ] **Step 1: Write the failing tests** — the old analysis stays while a scan runs and after a cancelled or failed one; a second `scan` or `confirm` while one runs does nothing; after a run a new scan starts; `neverTouch` saves, and the item is not offered at once; the sidebar changes screens by click and by ⌘1 to ⌘5; every tier mark shows its word.

- [ ] **Step 2: Implement. Step 3: Verify** `flutter test test/app` and `flutter run -d macos` shows the empty shell in the reference look. **Step 4: Commit** — "Add the window and its look"

---

### Task 16: Overview

**Files:**
- Create: `lib/app/screens/overview.dart`; Test: `test/app/overview_test.dart`

- [ ] **Step 1: Write the failing widget tests** at 1400×900 and 1100×720, text scale 1.0 and 1.3, no overflow:

```dart
testWidgets('says what is free, calmly', …);     // '38.0 GB free of 500.0 GB', 'Your target is 80.0 GB'
testWidgets('ten categories, each with what can go', …);
testWidgets('Free button prepares the plan and opens it', …);  // 'Free 42.0 GB'
testWidgets('at the target: button is "Free everything safe"', …);
testWidgets('scanning: folders read, Cancel, old results still there', …);
testWidgets('no Full Disk Access: a row says so and opens Settings', …);
testWidgets('tree opens a folder; an item in it opens its card', …);
testWidgets('first start without results offers Scan', …);
```

- [ ] **Step 2: Implement** the ring (used, T0, T1, T2, free; its figures also as text and as one semantics label), three totals, the button with "Prepares a plan. Nothing is removed until you approve it.", the cards in two columns, and the switch Top ten / Tree. Clicking a card opens What can go filtered by its category. **Step 3: Verify** — PASS. **Step 4: Commit** — "Show what fills the disk"

---

### Task 17: What can go, and the item card

**Files:**
- Create: `lib/app/screens/what_can_go.dart`, `item_card.dart`; Test: `test/app/what_can_go_test.dart`

- [ ] **Step 1: Write the failing widget tests** — filters All, Safe, Likely fine, Your call, Not offered; search by name, owner and path; arrow keys move the selection; the card shows what it is, "If you remove it", "To get it back", evidence with sources (closed at first), files with Reveal; one button per action with its size and "to Trash" or "deleted"; a not-offered item shows its reason and no removal button; "Never touch this" asks once, then updates; an empty result says "Nothing matches" with a way to clear the search.

- [ ] **Step 2: Implement; Step 3: Verify** — PASS. **Step 4: Commit** — "Explain each thing"

---

### Task 18: Plan, run and result

**Files:**
- Create: `lib/app/screens/plan_screen.dart`, `run_screen.dart`; Test: `test/app/plan_screen_test.dart`

- [ ] **Step 1: Write the failing widget tests**

```dart
testWidgets('T2 rows start off; totals and button follow the switches', …);  // 'Remove 39.1 GB'
testWidgets('more than three of a category fold into one row with one switch', …);
testWidgets('short of the goal is said with what to do', …);
testWidgets('a second confirmation lists what cannot be undone', …);  // and is absent for T0 plus Trash rows
testWidgets('nothing selected: the button is off', …);
testWidgets('dry run shows "would free" and changes nothing', …);
testWidgets('while removing: current row, progress, no second start', …);
testWidgets('result: freed, skipped with reasons, the gap, history problem', …);
```

- [ ] **Step 2: Implement** as in the reference: ring with the selected amount against the goal; rows by tier with switches; "Empty what this plan puts in the Trash when it finishes" (off). Enter never triggers removal. **Step 3: Verify** — PASS. **Step 4: Commit** — "Review and remove"

---

### Task 19: History and settings

**Files:**
- Create: `lib/app/screens/history.dart`, `settings.dart`; Test: `test/app/history_test.dart`, `settings_test.dart`

- [ ] **Step 1: Write the failing widget tests** — history lists time, title, freed, reason and method; Restore appears only while the trashed file exists, reports an error in place, then shows "Restored"; deleted rows show how to get the thing back; settings change the target (10 GB steps, below the disk size), idle days, the size from which unknown things show, and the never-touch list (add by typing or dropping a folder, remove); a refused path (relative, missing) says why.

- [ ] **Step 2: Implement; Step 3: Verify** — PASS. **Step 4: Commit** — "Add history and settings"

---

### Task 20: Proof on a real Mac

**Files:**
- Create: `README.md`; Modify: spec §25 (what was verified), `docs/design/` only if the look changed on purpose

- [ ] **Step 1:** `make check` and `flutter build macos --release` — both succeed.
- [ ] **Step 2:** Run the app on the real home: scan, open every category, press "Free", then **Dry run**. Compare the total in use with `df` and three folder sizes with `du`; each within 1%.
- [ ] **Step 3:** Make a throwaway project in a temp folder (`node_modules` of 200 MB, file dates 100 days back) and a throwaway emulator-shaped folder; remove both through the app; check the project's folder is gone, the other is in the Trash, Restore brings it back, and History shows both.
- [ ] **Step 4:** Real removal of the person's own data happens only when they press the button themselves. Ask them to.
- [ ] **Step 5:** Compare the three screens with `docs/design/reference.html` side by side; fix differences in arrangement, palette and spacing.
- [ ] **Step 6:** `README.md`: what it does, what it never touches, how to build, how to allow Full Disk Access, that it is an early version. **Step 7: Commit** — "Document stage 1"
