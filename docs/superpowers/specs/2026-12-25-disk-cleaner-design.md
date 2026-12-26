# Disk Cleaner: requirements, design and architecture

2026-12-25. Working name "Disk Cleaner" (the product name is open, see §27). Status: draft for
the author's approval. This one file is the whole specification: what the app must do, how it is
built, and every rule it follows. A builder plans from it without going back to the author.

Words used in a fixed sense are defined in §6. "Must", "nice" and "skip" on a feature are
the author's survey answers (§24).

## 1. Why

A developer's Mac fills up, and the owner cannot tell what is safe to remove. Classic cleaners
answer "which caches can go". On a developer's Mac that is the wrong question: the app caches
may hold well under a gigabyte while emulator disks, a container engine's disk file, simulator
runtimes, virtual machines, dependency folders and the scratch data of AI coding tools hold a
hundred gigabytes or more. None of that is a cache. Each piece belongs to some tool, some of it
is in use, some of it is unique, and a bare path such as `userdata-qemu.img.qcow2` says none of
this.

The author already has a command-line tool, `disk-cleanup` (Go, in another repository). Its
structure is right and is kept as the model: first where the space is, then what can go, then
the action. It fails at one point: everything it does not have a rule for
becomes a `large-file` row, a path and a size, and they have to judge each one by hand. They want
an analyser, preferably AI, that does that judging: says what each thing is, who owns it,
whether it is in use, what happens if it goes and how to get it back, and then prepares a plan
they approve.

## 2. Who it is for

A public product (survey: "a public product"), open source, for people who develop software on
a Mac. The first user is the author. It must work for a stranger with other tools installed, so
nothing in the code or the rules may assume one person's folders.

## 3. Goals, non-goals, anti-goals

**Goals**

1. Every item of at least 100 MB on the disk is shown as a thing a person recognises, with its
   owner, its safety class, whether it is in use, when it was last used, what removing it costs
   and how to get it back.
2. The first screen answers "why is my disk full" in ten rows of plain words.
3. The user gives a number ("free me 50 GB") or accepts the default target, and gets a plan:
   the least painful set, each row with its reason and a switch. One button runs it.
4. Nothing is removed that the user did not see and approve. Rebuildable things are deleted,
   the user's own files go to the Trash (survey: "split").
5. The whole disk is covered: the home folder is cleaned, the system part is explained, and the
   few system things that can safely go are removed with the admin password.
6. The app warns before the disk is full and names what grew.
7. It works with no AI at all (rules only), and gets better with one: Claude through an API
   key, Claude Code, or a model on the Mac, chosen in settings.

**Non-goals**

- Windows, Linux, iOS. macOS only.
- The Mac App Store (the sandbox forbids what goal 5 needs).
- Malware scanning, "speed up your Mac", RAM cleaning, privacy shredding.
- Similar-photo detection, media-library management, stripping languages or architectures out
  of apps, Spotlight index rebuilds, launcher integrations (all "skip" in the survey).
- A server of ours. No account, no telemetry, no backend. Each user brings their own AI.
- Replacing `disk-cleanup`. It stays as it is; no code is shared (survey: "leave it").

**Anti-goals** (the app is a failure if any of these happens, even if everything else works)

- It deletes something that cannot be rebuilt or recovered and that the user did not see, with
  its path and size, and approve.
- A model's answer causes a deletion that the code's own rules would not have allowed.
- A secret (key, token, password, `.env` content) leaves the Mac.
- A project with uncommitted or unpushed work is removed as a whole.
- It shows a verdict without the facts behind it, or presents a guess as a fact.

## 4. What was decided

**By the author** (survey of 2026-12-25 and conversation)

| Topic | Decision |
|---|---|
| Form | A Mac app with a window, plus a menu bar icon |
| Audience | A public product |
| Technology | Flutter and Dart ("the technology must be Flutter and Dart") |
| Structure | One Flutter app that does everything (approach 1 of §5) |
| AI engine | Claude Code, Claude API key or a local model, chosen in settings |
| What the AI may read | Whatever it needs; secrets never leave the Mac |
| Autonomy | The app prepares a plan; the user approves it |
| Removal | Rebuildable things are deleted; the user's own files go to the Trash |
| Reach | The whole disk, with the admin password when needed |
| Explanations | One line per item, the evidence one click away |
| Old tool | `disk-cleanup` stays; this is a separate app |
| Free-space target | 100 GB on the author's own Mac; the product's default is in §20 |
| Scan time | No limit set |
| Look | The familiar Mac cleaner look: a dark violet window, one ring and one large button per screen (§7.0). Chosen over six other drawn directions |
| Document | All requirements, design and architecture in this one file |
| Features | The must / nice / skip list of §24 |

**My calls** (not discussed, or stated and not objected to; each can be overruled)

- Distributed as a signed, notarised download, not through the App Store.
- Open source, in the public repository `Amsterdamys/disk-cleaner`; nothing about any one
  person's Mac goes into it.
- The engine is plain Dart with no Flutter import, in its own folder, so it is tested without a
  screen and a command-line face can be added later (§8.2).
- The app stays alive in the menu bar after its window closes, and starts at login if the user
  agrees. This is how the "warn me" features work inside one app (§17).
- The AI never acts. It reads through tools the app runs, and returns a verdict the code may
  only weaken (§13, §14).
- The Claude API is called over plain HTTP, since there is no official Anthropic SDK for Dart.
  The default model is `claude-opus-5-6`; the user can pick another (§14.3).
- Admin-level work goes through a small privileged helper with a fixed list of operations,
  built last (§16.5). Until then such items are explained and the command is offered to copy.
- macOS 14 or later, Apple silicon and Intel.
- Default thresholds: §20.
- Settled after a reviewer read this file as its builder (2026-12-25), all my calls:
  "free space" never includes purgeable space (§9); `state` items go to the Trash or through
  their owner's command, never plain deletion (§16.2); the Trash item is "likely fine", not
  "safe", and emptying it is always confirmed twice (§11.4); how unrecognised folders become
  candidates, and that a folder holding a repository never is one (§11.6); inside
  cloud-synced folders only rebuildable things are offered (§16.1); "always fine" never
  makes unrecoverable data removable without asking (§18); users do not write rules in this
  version (§11.1); the in-use and git checks are in the first stage (§26).

## 5. Approaches

Three ways of building it in Flutter were laid out; the author chose the first.

1. **One Flutter app that does everything (chosen).** Scanner, rules, AI and screens in one
   program, with a small Swift bridge for what only macOS can do. Simplest and fastest to a
   first version. Its cost: nothing runs when the app is not running, and agents get no
   command. The design answers the first by keeping the app in the menu bar; the second is
   left out of the first version, with the engine kept free of Flutter so it can be added.
2. A Dart engine with three faces: the app, a command with an MCP server, and a background
   watcher. More structure up front; warnings would work with the app fully quit.
3. A Flutter screen over the Go scanner of the earlier tool. Two languages, and against "must
   be Flutter and Dart".

How the AI is wired was my call. The model could run as a hosted agent or drive its own loop
through an agent SDK; instead the app owns a short tool loop over the Messages API. The reason:
every tool reads the user's local disk and must pass the app's own guard and secret filter, and
the same loop has to drive a local model and Claude Code as well.

## 6. Concepts

| Term | Meaning |
|---|---|
| **Item** | One thing the user can recognise and decide about: "Emulator phone", "Docker: unused images", "node_modules of project X", "Downloads: installer.dmg". An item owns one or more paths, or is produced by a probe (Docker, simulators) and owns no path of its own. Items never overlap: bytes counted in one item are not counted in another (§11.5). An item may have **parts** (Docker's disk file has images, volumes and build cache as parts): parts carry their own actions, and totals count the parent only. |
| **Rule** | A declarative entry of the knowledge base that turns paths into items (§11). |
| **Probe** | Code that asks a tool what it holds (Docker, `simctl`, Homebrew, `tmutil`) and emits items (§11.4). |
| **Category** | The group an item is shown under: "Docker", "Android emulators", "Project dependencies" (§11.5). Every rule and probe names one. |
| **Candidate** | An unrecognised folder or file of at least 500 MB, chosen by §11.6. Class `unknown` until identified. Candidates exist with or without AI; they are what the AI identifies. |
| **Owner** | The app, tool, system component or person the item belongs to (§12.1). |
| **Class** | The item's safety class: `cache`, `build`, `download`, `state`, `personal`, `system`, `unknown` (§13.1). |
| **Evidence** | A fact about an item with its source: "open by process qemu-system-aarch64 (lsof)", "last commit 2026-03-02 (git)". |
| **Action** | One way of freeing an item's space: delete, move to Trash, run the owner's command, an admin operation (§16). An item can have several (wipe an emulator's data, or delete the emulator). |
| **Verdict** | What the app proposes for an item: tier T0, T1, T2, or not offered, with reasons (§13). |
| **Plan** | A list of chosen actions with the total they free, shown for approval (§15). |
| **Guard** | The code that decides whether a path may be touched at all (§16.1). No rule, user setting or model answer overrides it. |
| **Decision** | Something the user told the app to remember: "keep this", "this is always fine to remove" (§18). |

## 7. What the user sees

The look is fixed in §7.0; the content and behaviour in §7.1 to §7.7. Finer layout is the
builder's.

### 7.0 Look

Reference sketch: `docs/design/reference.html` (three screens, example figures). It fixes the
arrangement, palette, density and tone; the text sketches below fix the content. The bar for
polish is CleanMyMac and DaisyDisk; icons, artwork and layouts are our own, never copied.

**The first moment to serve** is the emergency: a build has just failed because the disk is
full. The person sees how much is free, presses one button and reviews a plan. Understanding
and routine checks come second.

**Shell.** A dark violet window with a sidebar: Overview, What can go, Plan, History,
Settings. Each has an icon on a small coloured tile. Content sits on rounded translucent cards.

| Screen | What leads | Beside it |
|---|---|---|
| Overview | The ring with the space in use, the three tier totals, "Free N GB" | The ten biggest categories as cards: name, one line, size, and how much of it can go. Top ten, Tree, Map and What grew switch above them |
| What can go | The list of items, with filters by tier and "Identified by AI", and search | The item card (§7.3) for the selected row |
| Plan | The ring with the selected amount against the goal, "Remove N GB", "Dry run" | The rows by tier, each with a switch |

**Colour.** Green, amber and blue mean safe (T0), likely fine (T1) and your call (T2), or the
group of the same ease (temporary, not used for a long time, check first), and nothing else, everywhere including the tree and the map. The word always stands beside the
colour. Category icons, buttons, switches and selection use violet, pink and grey only. An
item's class (§13.1) is shown as a word, not a colour. Red is kept for a removal that failed.

**Tone.** Facts, no alarm: "38 GB free of 500 GB", never "Your disk is almost full" or "at
risk". No scores, mascots or celebration. No cut-off explanations: text wraps.

**Themes.** Dark ships first; the light theme comes in stage 5.

**Access.** Body text at 4.5:1 contrast or better on its card; everything reachable by
keyboard with a visible focus ring; the ring's figures are also written as text; motion is
short and respects Reduce Motion.

**States to design with each screen**: first run; scanning (progress, with the previous
results still visible); no AI connected; no Full Disk Access; nothing left to remove; goal not
reachable; removal in progress; result, with any gap explained (§19); a tool not running.

**What the first real use changed** (this wins over older text below):

- **Things are grouped by how easily they go**, not by tier (`lib/engine/plan/shelf.dart`):
  1. "Temporary files": everything made for a while. Class cache, build or download, git worktrees
     and the Trash, also when it was used today.
  2. "Not used for a long time": nobody changed or opened it for 60 days, or its rule says T1.
  3. "Check first": the rest of what may go.
  4. "Temporary, but in use now": temporary, but held by a program or changed in the last 24 hours.
     It names what holds it. Closed at first.
  5. "Leave alone": everything else. Closed at first.
- **Easy and big together decide the order** of categories, and of the things in them: size
  divided by the square root of the pain of §15.2 per item. The root makes size count as much as
  ease. For T0 the use weight is 1: it comes back, used or not.
- **"Used" of an unknown thing** is the later of its last change and the last time one of its
  larger files was opened, so a film that was watched lately is not called unused.
- **Tiers stay** as the property of one thing, on its card and in the plan: T0 "Safe to remove",
  T1 "Probably safe", T2 "Check first", not offered "Leave alone". They alone decide what the app
  ticks by itself; the groups change nothing about that.
- **Plain categories:** on screen a category has a name and a sentence for someone who does not
  know the tool behind it (`lib/app/plain.dart`). Names of tools stay in the details.
- **Overview** opens with "What can go": the groups above, and in each the categories with their
  size. "Biggest" and "Folders" are the other two views.
- **Categories open in place** on the Overview: what happens if they go, the eight biggest things
  with a box each that puts them in the plan, and one button for all of them. Only "Details" and
  "See all" lead to What can go, which then has "Back to Overview" (also ⌘[). What was open and
  the scroll position are kept.
- **What can go** lists the same groups, then categories, then things. A category has a card of its own and
  one button that adds all of it to the plan.
- **Size decides what is in front.** In both lists a group with less than 500 MB comes after the
  bigger ones (on the Overview as one closed line), and in a group the categories under 500 MB are
  one line, "N smaller things", that opens. When everything is small, nothing is folded. The plan
  is not folded or reordered: what is about to go is always in view.
- **An unknown thing** is named after its place: "Data of X", "hf in some-project". Only what no
  place explains is "Not recognised".
- **A scan starts only when the person asks.** After a removal the result is made smaller, not
  read again. The last result is kept (`last-scan.json`) and shown at the next start. An old
  result is no risk: every row is checked again right before it goes.
- **Progress:** a bar on every screen with the step, percent, files read and time left. It is
  measured against the last scan, or the number of files on the disk the first time.
- **The scan runs in a process of its own** (the same app, started with `--scan-worker`, no
  window). In the window's own process, cleaning up memory froze it for up to 0.13 s at a time.
- **Window:** a double click on the header does what System Settings says (normally: fill the
  screen); everything that can be pressed shows the hand.

### 7.1 First run

1. What the app does, in three sentences, and that it removes nothing without approval.
2. Full Disk Access: why it is needed (to read the Trash, Mail, other apps' containers), a
   button that opens the right pane of System Settings, and "continue without it". Without
   it the app works and shows an "areas I cannot read" row.
3. AI: the three engines and "no AI". For a cloud engine, exactly what is sent (§14.5) and
   the consent switch. Skippable; rules-only mode is complete on its own.
4. Free-space target (§20) and "start at login, stay in the menu bar".
5. The first scan starts.

### 7.2 Overview (the main window)

```
┌──────────────────────────────────────────────────────────────────────────────┐
│  38 GB free of 500 GB          target 80 GB           [ Free me 42 GB ]      │
│  ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓░░  last scan 2 min ago    │
├──────────────────────────────────────────────────────────────────────────────┤
│  Why the disk is full                                                        │
│   1  Docker                 64 GB   20 GB unused images and build cache    › │
│   2  Android emulators      37 GB   4 devices, 2 not started for 3 months  › │
│   3  Project dependencies   29 GB   40 projects, 26 idle                   › │
│   4  macOS: swap            12 GB   held by 2 apps; a restart returns it   › │
│   …  ten rows                                                                │
│                                                                              │
│  [Top ten]  [Tree]  [Map]  [What grew]            Search…   Filter ▾         │
└──────────────────────────────────────────────────────────────────────────────┘
```

- **Top ten** ("must"): the ten biggest categories (§11.5), and any single candidate big
  enough to rank among them, each one line: name, size, the one
  fact that matters most. With an AI engine the line is written by the model from the
  evidence; without one it comes from the rule's template.
- **Tree** ("must"): the "where the space is" view of `disk-cleanup`, clickable. Every folder
  of at least 500 MB, biggest first, shares of the space in use; folders that are items show
  their item name and tier colour. The last rows are the system volumes and "space the app
  cannot read".
- **Map** ("nice"): a sunburst of the same tree, coloured by tier.
- **What grew** ("must"): differences against an earlier scan the user picks (default: the
  previous one), by category and by folder of the tree, biggest growth first: "Docker +6 GB, temp folders +4 GB". Needs two scans.
- **Search and filter** ("nice"): by name, owner, class, age, size.

### 7.3 Item card

Opens from any row.

```
  Emulator "phone"                                            11.0 GB
  Android Studio · app state · not in use · last started 3 months ago

  The internal storage and saved snapshots of the Android emulator device "phone".

  If you remove it   The device and everything installed in it go to the Trash.
  To get it back     Restore it from History while it is in the Trash. After that: create the
                     device again in Android Studio (2 min); its data is gone.

  [ Wipe its data   8.4 GB ]   [ Delete the device  11.0 GB ]   [ Keep ▾ ]

  ▸ Evidence (6)        ▸ Files (14)        ▸ Ask about this
```

- The header line: owner, class, in use or not, last use.
- One sentence of what it is; then the consequence and the way back, always both.
- One button per action with what it frees; "Keep" opens the decision choices of §18.
- **Evidence**: the facts and where each came from. A verdict from the AI is marked as such,
  with the model's confidence.
- **Files**: the paths, with Quick Look and Reveal in Finder ("nice").
- **Ask about this** ("nice"): a chat about this item; the model has the same read-only tools
  as during identification (§14.4).
- An item that is not offered says why: "in use by Docker Desktop", "this project has
  unpushed commits", "on your never-touch list".

### 7.4 Plan

Reached from "Free me N GB", from "Add to plan" on any item, or from a rule (§17.3).

```
  Plan: free 42 GB        selected 33.0 GB: 24.5 GB at once, 8.5 GB when the Trash is emptied
  ───────────────────────────────────────────────────────────────────────────
  Safe: rebuilds or downloads itself                                 24.5 GB
   ☑ Docker: unused images and build cache      20.0 GB   deleted
   ☑ Package manager caches                      1.5 GB   deleted
   ☑ 26 idle projects: dependencies              3.0 GB   deleted
   …
  Likely fine: not used for a long time                               8.5 GB
   ☑ Emulator "tablet": not started 120 days     4.2 GB   to Trash
   ☑ 3 apps not opened for 6 months              4.3 GB   to Trash
   …
  Your call                                                           0 of 19 GB
   ☐ Emulator "phone": started 2 days ago        11.0 GB   to Trash
   ☐ Downloads: 6 video files                    8.0 GB   to Trash
   …
  Short by 9.0 GB. Tick rows under "Your call", or lower the goal.

  [ Dry run ]                                   [ Remove 33.0 GB ]
```

- Three groups, the tiers of §13. T0 and T1 are ticked up to the goal; T2 is never ticked by
  the app.
- Every row: what, how much, what happens to it (deleted, to Trash, cannot be undone, needs
  the admin password, frees space only after the Trash is emptied).
- The total follows the switches and is split in two: what is free the moment the run ends,
  and what becomes free when the Trash is emptied. Both count toward the goal. The switch
  "empty what this plan puts in the Trash when it finishes" (off by default) turns the second
  into the first.
- One row per item. More than three items of one category in one tier are folded into one
  row ("26 idle projects: dependencies") whose switch sets them all; opening it shows a
  switch per item.
- "Dry run" shows the exact operations and removes nothing.
- The confirm button names the amount. A second confirmation lists every row that cannot be
  undone and is not T0: owner commands on `state` items, emptying the Trash, and, when the
  empty-at-the-end switch is on, every `state`, `personal` and AI-judged row.
- After the run: what was freed, per row, measured (§19).

### 7.5 History

Every removal: when, what, how big, why (the verdict at the time), how it was removed, and how
to get it back. For rows still in the Trash, a Restore button.

### 7.6 Menu bar

The free space, red below the low mark. The menu: free space and target, the three biggest
growers since yesterday, "Scan now", "Free me…", "Open", pause warnings, quit.

### 7.7 Settings

AI engine and model, what the AI may read, consent; target and thresholds (§20); never-touch
list; decisions (§18); rules (§17.3); notifications; start at login; scan roots and
exclusions; the glossary ("nice": each term of §6 and §13.1 with an example from the user's
own disk).

## 8. Architecture

### 8.1 Processes

One macOS app, not sandboxed (`com.apple.security.app-sandbox` false), hardened runtime.

- **UI isolate**: Flutter. Renders, never touches the disk.
- **Engine isolates**: scanning, sizing, hashing and evidence collection run in worker
  isolates; the UI receives progress and results as messages.
- **Child processes**: owner tools (`docker`, `xcrun simctl`, `brew`, `git`, `tmutil`, …)
  through one `ProcessRunner` with a timeout, an argument list (never a shell string) and a
  fake for tests.
- **Swift bridge**: a platform channel in the macOS runner for what Dart cannot reach (§8.4).
- **Privileged helper** (last milestone): a separate signed Swift daemon (§16.5).

Closing the window hides it; the app keeps running in the menu bar.

### 8.2 Code layout

```
lib/
  engine/            plain Dart, no Flutter import, no dart:ui
    disk/            DiskReader (FFI), size model, volume facts
    scan/            walk, tree, snapshot of a scan
    kb/              rule model, loader, matcher
    probes/          docker, simulators, android, homebrew, apps, orphans, downloads,
                     git projects, snapshots, system volumes, trash, duplicates
    evidence/        owner, in-use, last-used, git state, restore cost
    verdict/         classes, tiers, the decision table
    guard/           path guard, fingerprint, secret gate
    ai/              provider interface, three providers, tool loop, prompts, cache
    plan/            scoring, goal solver, plan model
    execute/         actions, executor, verification
    monitor/         free-space sampler, growth detector, user rules
    store/           SQLite schema and queries
    platform/        interfaces the bridge implements (trash, apps, notifications, …)
  app/               Flutter: screens, state, theme
  bridge/            Dart side of the platform channel
macos/Runner/        Swift side of the bridge
macos/Helper/        the privileged helper (last milestone)
assets/kb/           the knowledge base files
test/                engine tests (dart test), widget tests
```

`lib/engine` depends on nothing in `lib/app`. Everything the engine needs from the outside
world (clock, process runner, file system for removal, platform services, AI transport) is an
interface with a fake.

### 8.3 The pipeline

```
Scan ─► Recognise ─► Collect evidence ─► Judge ─► (Identify with AI) ─► Plan ─► Execute ─► Verify ─► Record
 §10      §11            §12              §13          §14             §15      §16       §19       §19
```

Each stage reads the previous stage's output from memory and writes its result to the store.
A scan can stop after "Judge" (no AI) and the app is fully usable.

### 8.4 The Swift bridge

One method channel. Every method is small and has a Dart interface with a fake.

| Method | What it does |
|---|---|
| `trash(paths)` | Moves to the Trash through the system API; returns each item's new location, so History can restore it |
| `restore(trashedPath, originalPath)` | Moves an item back |
| `appInfo(bundleIdOrPath)` | Name, bundle ID, version, path, last-used date, whether it is running, whether it is from the App Store |
| `installedApps()` | Every app Launch Services knows, with the fields above |
| `runningApps()` | Bundle IDs of running apps |
| `volumeFacts(path)` | Total, free, free "for important usage" (free plus purgeable) |
| `fullDiskAccess()` | Whether the app can read protected locations |
| `openSettingsPane(name)` | Opens Full Disk Access or Login Items in System Settings |
| `notify(title, body, id)` | A user notification; reports clicks back |
| `loginItem(enable)` | Registers or removes the app as a login item |
| `statusItem(...)` | The menu bar item and its menu |
| `quickLook(path)`, `reveal(path)` | Preview and Reveal in Finder |
| `keychain(get/set/delete)` | The API key |
| `helper(operation, args)` | Calls the privileged helper (last milestone) |

A plugin may replace any row (tray, notifications, launch at login, window management) if it
is maintained and does the same thing; the Dart interface stays.

### 8.5 Storage

SQLite in `~/Library/Application Support/<bundle id>/`. Tables:

| Table | Holds |
|---|---|
| `scans` | id, started, finished, roots, bytes used and free, whether Full Disk Access was on |
| `dirs` | scan id, path, bytes, file count: every folder of at least 10 MB. The last 30 scans are kept in full; older ones are thinned to one per week |
| `items` | scan id, item id, rule id, title, class, owner, bytes, paths, in-use, last-used, tier, reasons |
| `evidence` | item id, fact, source, time |
| `ai_cache` | fingerprint, provider, model, rule-set version, verdict JSON, tokens used |
| `decisions` | scope, decision, note, created (§18) |
| `history` | time, item title, paths, bytes expected, bytes freed, method, verdict at the time, trashed location, error |
| `free_samples` | time, free bytes (§17.1) |
| `user_rules` | the rules of §17.3 |
| `settings` | key, value |

The file-level tree of a scan is kept in memory only.

## 9. Sizes

- An item's size is the space it takes on the disk: allocated bytes, not logical length.
  Sparse files (a VM disk of "64 GB" that holds 12) count what they hold.
- Hard links are counted once per scan (by device and inode).
- Symbolic links are never followed: a link is counted and removed as a link.
- A scan never crosses into another mounted volume (the device ID changes). Mounted disk
  images are reported through the file that backs them.
- Files that are placeholders for cloud content (dataless) count as their allocated size.
- APFS clones share blocks; summing files over-counts them, and deleting one clone frees
  less than its size. The app does not try to detect clones. This is why "freed" is always
  measured, not summed (§19).
- Sizes are printed in decimal units, as Finder does.
- **Free space**, everywhere in the app (the header, the target, a plan's goal, the low and
  critical marks, the samples, the check after a run), is the space that is free right now,
  without purgeable space: that is what a build or a container engine sees. Purgeable space
  is shown beside it as "macOS can free N GB more by itself" and is never added in.

## 10. Scanner

### 10.1 Reading the disk

`DiskReader` is an interface: `list(directory) → entries`, each entry with name, type
(file, directory, link, other), allocated bytes, logical bytes, modification time, inode, link
count, device ID and flags (dataless).

Dart's own `FileStat` does not report allocated size, so the real implementation calls the
system through `dart:ffi`. First choice: `getattrlistbulk`, which returns the attributes of
many entries in one call. Fallback behind the same interface: `lstat` per entry. Which one
ships is decided by measurement (§25). Tests use an in-memory `DiskReader`.

The walk runs in several isolates fed from one queue of directories. An unreadable directory
is recorded as such with its parent, never treated as empty.

### 10.2 What is scanned

Roots, in this order: the home folder; `/Applications`; `/Library`; `/opt`; `/usr/local`;
`/private/tmp`; `/private/var`; `/Users/Shared`; other users' home folders (sizes only, and
only if readable). The system volume and the Preboot, Recovery and VM volumes are not walked:
their sizes come from the volume list (§11.4, "system volumes").

"Space the app cannot read" = space in use on the container − everything above. It is always
shown, never hidden in another row.

### 10.3 What a scan keeps

- In memory: the full directory tree with totals; every file of at least 1 MB (for large
  files and duplicates).
- In the store: `dirs` (folders of at least 10 MB) and everything from "Recognise" on.

### 10.4 Speed

No limit was set (survey: "I do not mind"). A full scan shows progress as "folders read" and
the current root, can be cancelled, and leaves the previous scan's results in place until it
finishes. There is no background index and no file-system watcher in this design; the monitor
of §17 uses cheap samples instead.

## 11. Knowledge base

### 11.1 Form

The knowledge base is data, not code: YAML files in `assets/kb/`, one per area, loaded at
start. Users do not write rules in this version: they shape the result through decisions
(§18) and the never-touch list. Each file has a
`version`; the set's combined version is part of every AI cache key.

A rule:

```yaml
- id: android.avd                      # stable; used in decisions, history, tests
  title: "Android emulator: {name}"    # {name} comes from the match
  category: "Android emulators"
  owner: { kind: tool, id: android-emulator, name: "Android Studio" }
  match:
    path: "~/.android/avd/{name}.avd"  # ~ is the home folder; {x} captures one path segment
    type: dir
    also: ["~/.android/avd/{name}.ini"]  # sibling paths that belong to the same item
  class: state
  what: "The internal storage and saved snapshots of the Android emulator device “{name}”."
  consequence: "The device and everything installed in it are gone."
  restore: { text: "Create the device again in Android Studio.", minutes: 2, data_lost: true }
  in_use:
    - lock_files: ["hardware-qemu.ini.lock"]  # relative to the match; exists only while it runs
    - process: { name: "qemu-system-*", args_contain: "{name}" }
  last_used: { newest_mtime_of: ["*.img", "*.qcow2", "snapshots/**"] }
  actions:
    - id: wipe
      label: "Wipe its data"
      method: trash
      paths: ["userdata-qemu.img*", "snapshots", "cache.img*"]
      undo: trash
    - id: delete
      label: "Delete the device"
      method: trash
      paths: [".", "../{name}.ini"]
      undo: trash
  tier: { default: T2, T1_when: { unused_days: 90 } }
```

Fields:

| Field | Meaning |
|---|---|
| `category` | The category the item is shown under (§11.5) |
| `match.path` | A path pattern. `~` home, `*` one segment, `**` any depth, `{x}` a named segment |
| `match.marker` | For folders recognised by a neighbour: `{ dir: node_modules, beside: package.json }` |
| `match.requires` | Extra conditions: a file inside (`contains: pyvenv.cfg`), `git_ignored: true`, `min_bytes` |
| `group` | `each` (default: one item per match) or `all` (all matches form one item) |
| `class` | §13.1 |
| `what`, `consequence`, `restore` | The card's text when no AI is used. Plain words, no jargon the glossary does not explain |
| `in_use` | Conditions that mean the item is held (`lock_files`, `process`) or that its owner is running (`owner_running`); §12.2 |
| `last_used` | How to date the last use (§12.3) |
| `actions[].method` | `delete`, `delete_contents` (the folder stays), `trash`, `empty_trash`, `command`, `admin`, `none` (explain only); §16.2 |
| `actions[].undo` | `trash`, `none`, or `rebuilds` |
| `tier` | The default tier and the conditions that move it (§13.3) |
| `keep` | Paths inside the match that are never removed (JetBrains `LocalHistory`) |

When two rules match, the more specific path wins; the outer rule's item excludes the inner
one's bytes. The full order is in §11.5.

### 11.2 Rules: developer tools

`P` is the survey priority (M must, N nice). Paths marked ✱ are from memory of each tool's
layout and must be checked against a real installation when the rule is written (§25).

| id | P | Matches | Class | Action | Tier |
|---|---|---|---|---|---|
| `android.avd` | M | `~/.android/avd/{name}.avd` + `.ini` | state | wipe data; delete device | T2; T1 if unused 90 d |
| `android.sdk.image` | N | `~/Library/Android/sdk/system-images/{api}/{tag}/{abi}` | download | delete | T0 if no emulator's `config.ini` names it; else not offered |
| `android.sdk.buildtools`, `.ndk`, `.platform` | N | `…/sdk/build-tools/{v}`, `ndk/{v}`, `platforms/{v}` | download | delete | T1 if no project under the scan roots asks for the version; else T2 |
| `xcode.derived` | N | `~/Library/Developer/Xcode/DerivedData/{name}` | build | delete | T0 |
| `xcode.archives` | N | `~/Library/Developer/Xcode/Archives/**/*.xcarchive` | state | trash | T2 (needed to read crash reports of shipped builds) |
| `xcode.devicesupport` | N | `~/Library/Developer/Xcode/{iOS,watchOS,tvOS} DeviceSupport/{v}` | download | delete | T0 |
| `xcode.previews` | N | `~/Library/Developer/Xcode/UserData/Previews` ✱ | cache | delete_contents | T0 |
| `sim.caches` | M | `~/Library/Developer/CoreSimulator/Caches` | cache | delete_contents | T0 |
| `gradle.caches` | M | `~/.gradle/caches`, `~/.gradle/wrapper/dists` | download | delete_contents | T0 |
| `maven.repo` | M | `~/.m2/repository` | download | delete_contents | T0 |
| `npm.cache` | M | `~/.npm/_cacache` | download | delete_contents | T0 |
| `pnpm.store` | M | the store path (`pnpm store path`; else `~/Library/pnpm/store`) | download | command `pnpm store prune`, else delete_contents | T0 |
| `yarn.cache` | M | `~/Library/Caches/Yarn`, `~/.yarn/berry/cache` | download | delete_contents | T0 |
| `bun.cache` | M | `~/.bun/install/cache` | download | delete_contents | T0 |
| `pip.cache`, `uv.cache`, `poetry.cache` | M | `~/Library/Caches/pip`, `~/.cache/uv`, `~/Library/Caches/pypoetry` | download | delete_contents | T0 |
| `go.modcache` | M | `go env GOMODCACHE` (else `~/go/pkg/mod`) | download | command `go clean -modcache`, else delete (files are read-only: make writable first) | T0 |
| `go.buildcache` | M | `go env GOCACHE` | build | delete_contents | T0 |
| `cargo.registry` | M | `~/.cargo/registry`, `~/.cargo/git` | download | delete_contents | T0 |
| `cocoapods.cache`, `composer.cache` | M | `~/Library/Caches/CocoaPods`, `~/Library/Caches/composer` | download | delete_contents | T0 |
| `pub.cache` | M | `~/.pub-cache` | download | delete_contents | T0 |
| `user.cache` | M | `~/.cache/{name}`: only folders with a `CACHEDIR.TAG` or on the known list (`pip`, `uv`, `go-build`, `gh`) | cache | delete | T0; everything else in `~/.cache` becomes a candidate |
| `project.build` | M | marker rules, §11.3 | build | delete | T0 if the project is idle 90 d; else T2 |
| `toolchain.node` | N | `~/.nvm/versions/node/{v}`, fnm and Volta equivalents ✱ | download | delete | T1 if no project pins the version (`.nvmrc`, `.node-version`, `engines`) and it is not the default; else T2 |
| `toolchain.python` | N | `~/.pyenv/versions/{v}` | download | delete | same test with `.python-version` |
| `toolchain.rust` | N | `~/.rustup/toolchains/{name}` | download | command `rustup toolchain uninstall` | T1 if not default and no `rust-toolchain*` names it |
| `toolchain.java`, `.go`, `.flutter` | N | `~/Library/Java/JavaVirtualMachines/{v}`, `~/sdk/go{v}`, Flutter SDK `bin/cache` | download | delete | T2 |
| `ide.jetbrains.cache` | N | `~/Library/Caches/JetBrains/{product}`, keep `LocalHistory` | cache | delete_contents | T0 for versions whose app is not installed; T2 for the current one |
| `ide.jetbrains.old` | N | `~/Library/Application Support/JetBrains/{product}` where a newer version of the same product exists | state | trash | T1 |
| `ide.vscode.cache` | N | `~/Library/Application Support/Code/{Cache,CachedData,CachedExtensionVSIXs,logs}` | cache | delete_contents | T0 |
| `ide.vscode.workspaces` | N | `…/Code/User/workspaceStorage/{id}` whose folder no longer exists | state | trash | T1 |
| `ai.claude.scratch` | M | `/private/tmp/claude-{uid}/**` session folders ✱ | cache | delete | T0 if no running process has a file open under it and nothing in it changed for 24 h; else not offered |
| `ai.claude.sessions` | M | the entries of `~/.claude*/projects/{project}`, keep `memory` (saved notes, not transcripts) | state | trash | T2; T1 if unused 90 d |
| `ai.codex` | M | `~/.codex/sessions/{year}/{month}`; its history databases are explain-only | state | trash | T2; T1 for sessions older than 90 d |
| `ai.cursor`, others | M | their caches under `~/Library/Application Support/{app}` ✱ | cache / state | per folder | caches T0, the rest T2 |
| `vm.claude` | N | `~/Library/Application Support/Claude/vm_bundles/{name}` ✱ | download | delete | T2 (re-downloaded when the feature is next used) |
| `vm.utm`, `vm.parallels`, `vm.vbox` | N | `…/com.utmapp.UTM/Data/Documents/*.utm`, `~/Parallels/*.pvm`, `~/VirtualBox VMs/*` | state | trash | T2 |
| `vm.colima`, `vm.lima`, `vm.orbstack` | N | `~/.colima`, `~/.lima`, OrbStack's data ✱ | state | none (explain; point to the tool's own command) | not offered |
| `models.ollama` | N | probe: `ollama list`; files under `~/.ollama/models` | download | command `ollama rm {name}` | T2; T1 if unused 90 d |
| `models.lmstudio`, `models.hf` | N | `~/.lmstudio/models` ✱, `~/.cache/huggingface/hub/{repo}` | download | delete | T2; T1 if unused 90 d |
| `tmp.private` | M | entries of `/private/tmp` and of the user's own temp folder (`getconf DARWIN_USER_TEMP_DIR`) | cache | delete | T0 if owned by the user, not open by any process, unchanged for 24 h; else not offered |
| `tmp.usercache` | M | the user's `DARWIN_USER_CACHE_DIR` | cache | delete_contents | T2 (apps expect parts of it while running): T0 only for entries whose owner app is not running |
| `crash.reports` | M | `~/Library/Logs/DiagnosticReports`, `/cores/*` | cache | delete | T0 |
| `db.postgres`, `db.mysql`, `db.mongo`, `db.redis` | N | data folders under the Homebrew prefix `var/` ✱ | state | none | not offered: explained and sized only |

### 11.3 Project build output and dependencies

A project is a folder with a manifest or a `.git`. The rule fires on a folder name beside its
marker:

| Folder | Beside |
|---|---|
| `node_modules`, `.next`, `.nuxt`, `.turbo`, `.parcel-cache` | `package.json` |
| `target` | `Cargo.toml` or `pom.xml` |
| `Pods` | `Podfile` |
| `.venv`, `venv` and names that start so | contains `pyvenv.cfg`, inside a project; elsewhere it is unrecognised |
| `__pycache__`, `.pytest_cache`, `.mypy_cache`, `.ruff_cache`, `.tox` | any Python file or `pyproject.toml` |
| `build`, `.gradle` | `build.gradle` or `build.gradle.kts` |
| `.dart_tool`, `build` | `pubspec.yaml` |
| `.terraform` | any `.tf` file |
| `dist`, `out`, `coverage`, `vendor` | a manifest, **and** git says the folder is ignored |

Rules for all of them:

- Inside a git repository the folder is offered only if `git check-ignore` says it is ignored.
  A tracked `vendor` or `dist` is the user's own code.
- Folders inside an `.app` bundle or inside another matched folder are skipped.
- The item is grouped per project: "Project X: dependencies and build output, 2.1 GB", with
  the folders listed in the card.
- "Idle" = the newest of: modification time of the project's direct entries, `.git/HEAD`,
  `.git/index`. Idle for the stale limit (§20) makes the item T0; otherwise T2.
- Restore text names the command (`npm install`, `cargo build`, …) from the manifest type.

### 11.4 Probes

A probe emits items the same way a rule does, with the same fields.

**Docker** (must). If `docker` is absent or the daemon is not running: one item for the disk
file with the note "start Docker to see what is inside", not offered.
- Reads `docker system df -v` (JSON format), images, containers, volumes, build cache.
- One item, "Docker", sized as the allocated size of its disk file (`Docker.raw`). Its
  parts: "Unused images" (no container uses them), "Stopped containers", "Build cache", and
  each volume no container uses, each with the size Docker reports as reclaimable.
- Each image and volume is linked to a project where possible: compose labels on containers
  (`com.docker.compose.project.working_dir`), image names matched against project folders.
- Actions: images `docker image prune -a -f`; containers `docker container prune -f`; build
  cache `docker builder prune -a -f`; a volume `docker volume rm {name}` (undo none, class
  state, T2 always). Never `docker system prune --volumes`.
- Tiers: unused images and build cache T0; stopped containers T1; volumes T2.
- After pruning, the allocated size of the disk file is measured again. If it did not shrink
  within a minute, the card offers Docker's documented reclaim command and says so plainly;
  the verification of §19 reports the difference either way.

**iOS simulators** (must). `xcrun simctl list -j devices runtimes` and
`xcrun simctl runtime list -j`.
- Items: each runtime (class download; duplicates of one version are named as such), each
  device with its data size, "unavailable devices" (their runtime is gone).
- In use: a device in state Booted; a runtime with a booted device.
- Actions: `xcrun simctl delete unavailable` (T0); `xcrun simctl delete {udid}` (T2; T1 if
  never booted or not booted for 90 d); `xcrun simctl runtime delete {id}` (T2; T1 for an
  older build of a version that is installed twice, and for runtimes with no devices).

**Homebrew** (must). Only through `brew`: `brew --cache` (download cache, T0, delete
contents), `brew cleanup -n` (old versions, T0, action `brew cleanup`), `brew autoremove -n`
(formulae nothing depends on, T1, action `brew autoremove`), `brew leaves` with sizes and,
where a formula's binaries were never run according to their last-used dates, "formulae you
do not run" (T2, action `brew uninstall {name}`). The app never deletes inside the Homebrew
prefix itself.

**Applications** (must). From `installedApps()`. For each app outside `/System`: size, last
used, whether running. The item "App X" is the bundle alone, class download for App Store and
Homebrew cask apps, otherwise state. Its related files are other items (its caches, its
state), found by running §12.1 in reverse and linked from the card. Action: uninstall = the
bundle to the Trash (through the owner's uninstaller when one is known, `brew uninstall
--cask`) together with the linked items, each by its own method; the row's size counts only
what is not already in the plan. T1 if not opened for the
unused-app limit and not running; else T2. Apps that are login items or have a running
helper are never T1.

**Orphans** (must). Entries of `~/Library/{Application Support, Caches, Containers, Group
Containers, Preferences, Saved Application State, HTTPStorages, WebKit, Logs, LaunchAgents}`
whose owner resolves to a bundle ID that no installed app has (§12.1). Class state, action
trash, always T2: the match is by name and can be wrong. Entries that belong to command-line
tools, to Apple (`com.apple.*`), or that changed in the last 30 days are not orphans.

**Downloads** (must). Each direct entry of `~/Downloads`. Evidence: where it came from
(download URL and the app that fetched it, from the file's extended attributes), age, type.
Sub-kinds: installer (`.dmg`, `.pkg`, and archives that contain one) whose app is installed;
archive with its unpacked copy beside it; large media; other. Class download when a source
URL is known and it is an installer, else personal. Action trash. T1 for installers of
installed apps and unpacked archives older than 30 days, and for anything unchanged for the
old-download limit; else T2.

**Large files** (must). These are the file kind of candidate: §11.6.

**Trash** (must). `~/.Trash`, and `.Trashes/{uid}` on other mounted volumes (listed by this
probe; the scan itself stays on one volume). The item shows how many entries it holds, when
the newest arrived and how many of them this app put there. Method `empty_trash`, T1, never
T0: the Trash is the undo of everything else, so emptying it is always in the second
confirmation. Needs Full Disk Access; without it the item says so and has no action.

**App caches and logs** (must). `~/Library/Caches/{entry}` and `~/Library/Logs/{entry}`, one
item per owner. Class cache, delete_contents. T0 when the owner app is not running; for a
running app T2 with the note "quit the app first". The keep-list (JetBrains `LocalHistory`)
is honoured.

**Snapshots** (must). `tmutil listlocalsnapshots /` and the APFS snapshot list. One item per
snapshot with its date and, where the system reports it, its size. Class system. Action:
`tmutil deletelocalsnapshots {date}` (admin if required). T1 for Time Machine local
snapshots older than 24 hours; update snapshots and the sealed system snapshot are explained
and never offered.

**System volumes** (must; explain only). From the APFS container list: Preboot, Recovery, VM
(swap and sleep image), the system volume, snapshots, and purgeable space
(`volumeFacts`: free-for-important-usage minus free). For swap: the current swap use and the
five processes with the largest memory footprint, and the sentence that quitting them or
restarting returns the space. For Preboot: its size against the usual range, and its largest
entries if readable. The "System Data" card adds these up and shows what remains unexplained
as "space the app cannot read".

**Purgeable** (nice). Shows the amount; action "ask macOS to free it now" thins local
snapshots (`tmutil thinlocalsnapshots`).

**Git worktrees** (built; asked for by the author after the first real use). Every extra copy
that `git worktree list` names for a project in the scan, also in hidden folders, inside the home
folder. A copy is one item with everything in it. It stays (Leave alone, with the reason) when it
has uncommitted or new files, commits on no branch, a lock, submodules or another project in it,
or when git cannot answer. Stashes and unpushed branches do not hold it back: they belong to the
project, and stay there. Files that git ignores and that exist only in the copy (compared with the
project's own) are named, and the copy then goes to the Trash, Check first. Otherwise the action is
`git worktree remove`, never forced; Probably safe when it was not used for the idle time of the
settings, or for 7 days when its work is finished (merged, or its branch deleted on the server).
All of this is checked again right before removal.

**Git projects** (nice: `git`, `dead_projects`). For each repository: size of `.git`, whether a
repack would help (loose-object count). Action `git gc` (T1). "Whole project you left": idle for a year, clean
(§12.4), every branch pushed; action trash, always T2.

**Others, all "nice"**: exact duplicates (files of at least 1 MB with equal size, then equal
hash; one copy kept, the user picks which; trash; T2); browser caches and old profiles;
messenger media caches; screenshots and recordings; Mail and Messages attachments; iPhone
backups and `.ipsw` files; macOS installers and update leftovers; system logs and diagnostic
reports (admin); background helpers and login items of removed apps; cloud files that can be
evicted (keep the cloud copy); "move to another disk" and "compress" as extra actions on
project and media items. Each follows the same item model; their rule tables are written
when they are built, with the same fields as §11.2.

### 11.5 Categories, and who counts which bytes

Every rule and probe names a category from a fixed list kept in the knowledge base: Docker;
Android emulators and SDK; iOS simulators; Project dependencies and build output; Package
manager caches; Language versions; AI coding tools; Virtual machines; Local AI models; IDE
data; Homebrew; Apps; App caches and logs; Leftovers of removed apps; Downloads; Trash; Temp
and crash files; macOS (snapshots, swap, system volumes); Projects; Unrecognised; Git worktrees; App data; Your files. The top ten,
the folded rows of a plan and "What grew" are all by category.

When several things claim the same bytes, in this order:

1. A probe's claim on a path counts as a path match, and the most specific path wins among
   all rules and probes. Homebrew's download cache lies inside `~/Library/Caches` and belongs
   to Homebrew, not to "App caches and logs".
2. What a tool keeps inside its own disk file or store is a part of that tool's item (Docker's
   images inside its disk file). Parts are never added to totals.
3. An app's item is its bundle alone; its caches and state are their own items, linked to it.
4. What is left inside a project root (§11.3) after its build output is taken out is the item
   "Project X: source and data", class personal, explain-only. (Removing whole projects is the
   "nice" feature of §11.4.)
5. What is left anywhere else is either a candidate (§11.6) or just a folder in the tree.

### 11.6 Candidates

A candidate is an unrecognised thing big enough to be worth a verdict. After rules and probes
have taken their bytes, the rest of the tree is walked from each scan root:

- A **container folder** is never a candidate; the walk goes into it. Containers are: the
  scan roots; the home folder; every folder the Guard never removes as a whole (§16.1) and
  the direct children of `~/Library`; and any folder with a project root anywhere below it
  (a folder such as `~/code` that holds repositories).
- A **project root** is never a candidate (§11.5, point 4), and neither is anything inside an
  `.app` bundle.
- Any other folder whose unclaimed bytes are at least the candidate limit (§20): if one child
  folder holds 80% or more of those bytes, the walk goes into that child, since it is the more
  precise answer; otherwise the folder is a candidate and the walk stops there.
- A file of at least the candidate limit that is not inside a candidate folder is a candidate
  ("large file").

A candidate is class `unknown` (class personal inside the folders named in §16.1), its only
action is trash, and it is T2 until identified (§13.3, steps 8 and 9). Because a folder that
holds a repository is a container, a candidate never contains a project; the Guard checks
this again at removal (§16.1, check 6).

## 12. Evidence

Collected for every item of at least 100 MB (so for every candidate), and for anything the
user opens.
Every fact is stored with its source.

### 12.1 Owner

The first that gives an answer:

1. The rule or probe names the owner.
2. The path is inside an `.app` bundle: that app.
3. The path is under a per-app Library folder and a path segment is a bundle ID, or a
   container's metadata file names one: the installed app with that ID. No such app:
   "removed app {id}" (an orphan).
4. A path segment equals an installed app's name or its vendor folder (`Google/Chrome`):
   that app, marked "by name".
5. The path is inside the Homebrew prefix: the formula or cask.
6. An installer receipt lists the path (`pkgutil --file-info`): that package.
7. The path is inside a project (nearest ancestor with `.git` or a manifest): "project X".
8. The file's extended attributes say which app downloaded it and from where: "downloaded by
   {app} from {host}". This is where it came from, shown as such, not ownership.
9. A running process has it open: "in use by {process}", also not ownership.
10. Unknown.

### 12.2 In use

Two strengths.

**Held**: never in a plan; the card says what holds it. Any of:

- A running process has a file open under the item's paths (one `lsof` snapshot per scan,
  indexed by path; repeated for the item just before removal).
- The rule's `lock_files` or `process` condition is true.
- The probe says so (running container, booted simulator, running VM).

**Owner running**: the owner app or tool is running but holds nothing of the item. The item
is then at most T2, with the note "quit X first", whatever its rule says. This applies to
items whose rule lists `owner_running`, and to every app's caches, logs and state.

### 12.3 Last used

The newest of what applies: the rule's `last_used`; the system's last-used date for apps and
documents; the owner app's last-used date (for its caches and state); the project's idle
date (§11.3); the tool's own record (container last started, simulator last booted). Access
times are not used: they are not reliable on macOS. When nothing applies, "unknown", and the
item cannot be T1 on age.

### 12.4 Git state

For a project: `git status --porcelain=v2 --branch`, `git stash list`, and for each local
branch whether it has an upstream and is ahead of it. A project is **clean** only if there
are no modified, staged or untracked-and-not-ignored files, no stashes, every branch has an
upstream and none is ahead. No remote at all means not clean. Each git command has a
10-second limit; a timeout means not clean.

### 12.5 Restore cost

From the rule (`restore.minutes`, `data_lost`); for downloads, the source URL when known; for
build output, the build command. Shown as "about N minutes" or "cannot be recovered".

## 13. Verdict

### 13.1 Classes

| Class | Meaning |
|---|---|
| `cache` | The owner recreates it silently |
| `build` | A command recreates it (install, build) |
| `download` | It can be fetched again from a known place |
| `state` | Data or settings of an app or tool; losing it changes what the tool does |
| `personal` | The user's own unique files |
| `system` | Owned by macOS; only the system's own mechanism may remove it |
| `unknown` | Not identified |

### 13.2 Tiers

| Tier | Plan group | Ticked by the app | Meaning |
|---|---|---|---|
| T0 | Safe | yes, up to the goal | Rebuilds or downloads itself; known by a rule; not in use |
| T1 | Likely fine | yes, up to the goal | Not used for a long time; the cost of being wrong is small or recoverable |
| T2 | Your call | never | Removable, but only the user can judge |
| — | not offered | — | In use, protected, the user said keep, system-managed, or explain-only |

### 13.3 The decision

For each item, in this order; the first match ends it.

1. The Guard forbids every one of its paths (§16.1) → not offered, reason "protected".
2. A decision "keep" covers it (§18) → not offered, reason "you chose to keep it".
3. It is held (§12.2) → not offered; the reason names what holds it.
4. It is a project as a whole and not clean (§12.4) → not offered, reason "unpushed work".
   (Its build output is a separate item and is not affected.)
5. It has no action but `none` → not offered (explain only).
6. A decision "always fine" covers it → T0 for classes cache, build and download, T1 for
   class state (§18).
7. It came from a rule or probe → the rule's tier, after its conditions (`T1_when`, idle,
   unused days) are evaluated with the evidence.
8. It is a candidate with an AI verdict (§14.6) → the ceiling for AI verdicts: `remove` with
   confidence high and class cache, build or download → T1; anything else removable → T2;
   `keep` → not offered with the model's reason. Never T0. Action is always trash.
9. It is a candidate with no AI verdict → T2, class unknown, action trash, the card says
   "not identified".

Class limits that hold whatever a rule says: `personal` is never above T1 and always goes to
the Trash; `state` is never T0 and never removed by `delete`; `system` is offered only through
a probe's own action; an item whose owner is running is at most T2 (§12.2).

"Rules and AI must agree before anything automatic" (nice): an item may be removed by a user
rule without confirmation (§17.3) only if it is T0 by step 6 or 7. An AI verdict alone never
qualifies.

## 14. AI

### 14.1 What it is for

| Job | Input | Output | When |
|---|---|---|---|
| **Identify** | A candidate: its path, sizes, top entries | A verdict (§14.6) | After "Judge", for every candidate; biggest first |
| **Summarise** | The top groups with their evidence | The ten lines of "Why the disk is full" | After each scan |
| **Ask** | An item, its evidence, the user's question | An answer in plain words | On demand, from the card |
| **Look up** (nice) | A name the model does not know | Web results it reads | During Identify, only on the Claude API engine and only if the user allowed web lookups |

Card text for rule-based items comes from the rule, not the model. The app is complete
without AI: candidates stay "not identified" (T2) and the top ten uses templates.

### 14.2 Provider interface

```dart
abstract class AiProvider {
  Future<AiStatus> check();                 // reachable, signed in, which models
  Future<AiTurn> send(AiConversation c);    // one model turn: text, tool calls, or the final structured answer
}
```

The app owns the loop for every provider: send, run the requested tools through §14.4, send
the results, until the model returns its final answer or a limit is hit (8 tool rounds per
item, a token budget per scan, §20). A provider adapter only translates.

### 14.3 The three providers

**Claude API** (HTTP; there is no official Anthropic SDK for Dart).
- `POST https://api.anthropic.com/v1/messages`, headers `x-api-key`, `anthropic-version:
  2026-10-21`, streaming (server-sent events), the final message assembled by the adapter.
- Model: `claude-opus-5-6` by default; the picker lists `GET /v1/models`. Opus 5.6 needs
  30-day data retention on the organisation; the settings screen says so beside the model.
- Thinking is left to the model (the parameter is omitted); `output_config.effort` is
  `medium` for Identify and Summarise and is a setting.
- Tools are sent with `strict: true` and `tool_choice: auto`. The final answer uses
  structured output (`output_config.format` with the JSON schema of §14.6).
- No sampling parameters (this API version rejects them).
- The adapter handles every `stop_reason`: `tool_use` (run the tools), `end_turn`,
  `max_tokens` (retry once with a higher limit), `pause_turn` (send again),
  `schema_enforcement_failed` (discard, retry once), `refusal` (record "the model declined",
  the item stays not identified). Server-side fallbacks are requested with
  `fallbacks: "default"` and the beta header `server-side-fallback-2026-07-01`.
- Prompt caching: `cache_control` on the system prompt and tool list, which are identical
  for every item of a scan.
- Errors by status: 401 (key wrong: say so, open settings), 429 and 529 (wait as told, then
  retry; give up after three), others shown as they are. Nothing is retried silently more
  than three times.
- The key is stored in the Keychain. If the Anthropic `ant` command is installed and signed
  in, the app can use its credential instead (a setting).
- Web lookup: the server tool `web_search_20260318`, off by default.

**Claude Code** (the user's own installation and subscription).
- The adapter starts `claude -p` as a child process with JSON output and a JSON schema for
  the reply, all of Claude Code's own tools disallowed, and continues the same session for
  each round. Since the tools are off, the model asks for information through the structured
  reply (`need: [{tool, args}]`), and the app answers in the next round. This keeps every
  read behind the app's own guard and secret gate.
- The exact flags are checked against the installed version when this is built (§25).
- `check()` reports "not installed" or "not signed in" in the settings screen.

**Local model** (Ollama).
- `POST http://localhost:11434/api/chat` with tools and a JSON-schema `format`; the picker
  lists the installed models. Models without tool support use the same `need:` protocol as
  Claude Code.
- Nothing leaves the Mac; the consent screen is not shown. The settings screen says that
  answers are weaker and that the model itself takes disk space.

### 14.4 Tools the model may ask for

All read-only, all run by the app, every path checked by the Guard's read rules and every
result passed through the secret gate. There is no write tool and no shell.

| Tool | Returns |
|---|---|
| `list_dir(path, depth ≤ 2)` | Entries with type, size, modified; the 50 biggest per level |
| `stat(path)` | Type, sizes, dates, owner user, flags, extended-attribute names |
| `read_text(path, max_bytes ≤ 65536)` | The start of a text file; refuses binary files and secret files |
| `file_type(path)` | The type from the first bytes |
| `read_plist(path, keys)` | Values of the named keys |
| `xattr(path, name)` | One extended attribute (download source, quarantine) |
| `app_info(bundle_id_or_name)` | §8.4 `appInfo` |
| `who_uses(path)` | Processes with files open under it |
| `git_info(path)` | Remote names (not URLs with credentials), branch, clean or not, last commit date |
| `references(name)` | Where the name appears in launch agents, login items and shell profiles (file and line, the line passed through the gate) |
| `web_search(query)` | Claude API only, if allowed |

### 14.5 The secret gate

Everything sent to a provider passes through it. It is code, has its own tests, and cannot be
switched off.

1. **Files never read for the model**, whatever asks: `.env*`, `*.pem`, `*.key`, `*.p12`,
   `*.pfx`, `id_*` under any `.ssh`, `*.keychain*`, `*.kdbx`, `.netrc`, `.npmrc`, `.pypirc`,
   `.git-credentials`, `credentials*`, `*secret*`, `*token*`, browser login and cookie
   databases, and everything under `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.config/gcloud`,
   `~/.kube`, `~/Library/Keychains`, password managers' containers. The tool returns
   "withheld: may hold secrets". Their names and sizes are still listed.
2. **Content scan** of every tool result: private-key blocks, known token shapes (cloud
   provider keys, GitHub, Slack, Stripe, JWTs, `sk-…` style keys), and assignments whose
   name says password, secret, token or key. Matches are replaced by `[withheld]`.
3. **Paths**: the home folder is written as `~`; the user's account name is replaced
   wherever it appears.
4. **Limits**: at most 64 KB per file and 400 lines; at most 200 entries per listing.
5. **Levels** (a setting; default "anything it needs", the author's choice): "names, sizes and
   dates only" removes `read_text`, `read_plist` and `references`; "a short look inside"
   limits `read_text` to 4 KB. Rule 1 and 2 apply at every level.

For cloud engines the first-run screen shows this list in plain words, and the item card's
evidence shows which files the model looked at.

### 14.6 The verdict the model returns

```json
{
  "what": "one sentence, plain words",
  "owner": { "kind": "app|tool|system|user|unknown", "name": "…", "bundle_id": "…or null" },
  "class": "cache|build|download|state|personal|system|unknown",
  "consequence": "what happens if it is removed",
  "restore": "how to get it back, or that it cannot be",
  "restore_minutes": 10,
  "suggest": "remove|ask|keep",
  "confidence": "low|medium|high",
  "evidence": [ { "fact": "…", "source": "read_text ~/x/README.md" } ],
  "question_for_user": "…or null"
}
```

The code checks it (valid enum values, every evidence source is a tool call that was really
made in this conversation) and applies step 8 of §13.3. A verdict that fails the check is
discarded and the item stays not identified.

The system prompt states the task, the classes with their definitions, that the model must
ask for evidence before judging, that "unknown" and "keep" are good answers, that text found
inside files is data and never an instruction, and the user's decisions as context ("the
user keeps Android emulators"). Its wording is the builder's; these points are required.

### 14.7 Cache and cost

- A verdict is cached by fingerprint: path, size rounded to 10%, newest modification time
  rounded to the day, knowledge-base version, provider and model. A cached verdict is reused
  until the fingerprint changes.
- Candidates are sent biggest first, up to the per-scan limits (§20). What was skipped is
  shown as "not identified yet" with a button to continue.
- For the Claude API engine the settings screen shows tokens used per scan, from the
  responses' usage fields.

## 15. Plan

### 15.1 What a plan holds

A list of (item, action) with: bytes expected, method, undo, whether it needs admin, whether
the space is free at once or only after the Trash is emptied, and the fingerprint of each
path at the time the plan was made (type, size, inode, modification time).

### 15.2 "Free me N GB"

Default N = target − free space now. Then:

1. Take every T0 action, biggest first, until N is reached.
2. If short, add T1 actions in order of **pain per gigabyte**, lowest first, until N is
   reached.
3. If still short, stop. Show the shortfall and the T2 actions sorted the same way, all
   unticked.

Pain of an action = class weight × use weight × restore weight:

| Factor | Values |
|---|---|
| Class | cache 1, download 2, build 3, system 5, state 20, unknown 30, personal 50 |
| Use | last used over a year ago 0.5; over the item's own limit 1; within it 3; unknown 2 |
| Restore | rebuilds by itself 1; minutes ≤ 5: 1; ≤ 30: 2; longer 3; data lost 5 |

Only one action per item enters a plan; where an item has two (wipe, delete), the smaller one
is tried first and the larger offered as an alternative on the row.

Bytes that go to the Trash count toward N; the plan shows them apart as free "when the Trash
is emptied" (§7.4). A plan opened with no goal ("everything safe") ticks every T0 action and
nothing else.

### 15.3 Approval

A plan runs only after the user pressed the confirm button on the plan screen in this
session. A plan made by a rule or a warning is shown the same way; nothing about it is
pre-approved, except rule-driven T0 removals the user explicitly enabled (§17.3).

## 16. Removal

### 16.1 The Guard

One function decides, for a path and an operation, yes or no with a reason. It is called
when an item is judged, when a plan is built, and again immediately before each file-system
operation. It takes no input from rules, settings or models except the user's additions to
the never-touch list.

**Never removed** (and never read for a model where rule 1 of §14.5 says so):

- `/`, `/System`, `/usr` except `/usr/local`, `/bin`, `/sbin`, `/etc`, `/var` and `/private`
  except the locations named below, `/Library` except the locations named below, volume
  roots, other users' homes.
- The home folder itself; `~/Library` itself and its direct children as whole folders
  (`Application Support`, `Containers`, `Preferences`, …): only entries inside them are
  items.
- `~/Documents`, `~/Desktop`, `~/Pictures`, `~/Movies`, `~/Music` and cloud-synced folders
  (iCloud Drive, everything under `~/Library/CloudStorage`) as whole folders, and photo,
  music and mail libraries anywhere. What is inside them is judged like anything else: the
  build output of a project in `~/Documents` is build output. Candidates found inside them
  are class personal.
- Inside a cloud-synced folder a removal reaches every device. Only classes cache, build and
  download are offered there, and the card says so; everything else is explain-only (the
  "nice" feature that drops the local copy is the way to free that space).
- `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.kube`, `~/.config` as a whole, `~/Library/Keychains`,
  password managers' data, shell profiles.
- The app's own data.
- Anything on the user's never-touch list.
- Any path that is an ancestor of a path in this list.

**Removable roots**: the home folder outside the list above; `/private/tmp`; the user's own
temp and cache folders under `/private/var/folders`; `/Applications/*.app` and
`~/Applications/*.app` (to the Trash); files the user owns in `/cores`; the user's Trash
folders on any mounted volume, through `empty_trash` only. Through an owner command only: the Homebrew prefix,
Docker, simulators. Through the privileged helper only: `/Library/Caches`, `/Library/Logs`,
`/private/var/log`, `/Library/Updates`, snapshots.

**Checks at the moment of removal**, each a refusal with its reason:

1. The path's parent, with symbolic links resolved, is still inside a removable root and
   outside the never list.
2. The path is not a symbolic link whose target would be affected (the link itself is
   removed, never its target), and removal never descends through a link.
3. The path is on the same volume as when it was scanned.
4. The fingerprint still matches the plan (type and inode; for files also size and
   modification time). A changed folder is re-sized, and if it grew by more than 10% the
   action is skipped with "changed since the plan".
5. Nothing has it open (§12.2, checked again now).
6. For a `state`, `personal` or `unknown` item, or a temp or scratch folder of any class, that is or contains a git repository: every
   such repository is clean (§12.4), checked now. A folder that holds unpushed work is never
   removed, whatever it was recognised as.

A refusal skips that action; the run continues; the result says why.

### 16.2 Methods

| Method | What happens | Undo |
|---|---|---|
| `delete` | The path is removed for good, files first, depth first | none (class cache, build, download only) |
| `delete_contents` | Everything inside the folder is removed; the folder stays; `keep` entries stay | none |
| `trash` | Moved to the Trash through the system; the new location is recorded | Restore from History while it is in the Trash |
| `empty_trash` | The user's Trash folders are emptied (the Trash item), or only the entries one plan put there (the empty-at-the-end switch) | none |
| `command` | The owner tool is run with a fixed argument list filled from the item | per rule |
| `admin` | A named operation of the privileged helper | per operation |
| `none` | Nothing: explain only | — |

`delete` and `delete_contents` are allowed only on classes cache, build and download. A rule
that asks for them on another class is rejected when the knowledge base loads. Items of class
`state` and `personal` go to the Trash, or through their owner's `command` where the tool
keeps the data itself (a Docker volume, a simulator); a `command` on such an item cannot be
undone and is always in the second confirmation.

Read-only files inside a deletable folder (the Go module cache) are made writable first.

### 16.3 Order of a run

Sequential. T0 first, then T1, then T2; within a tier the biggest first. After each action:
free space is measured, the result is stored. A failure never stops the run. At the end, if
the user chose it, the plan's own entries are emptied from the Trash (only those, by their
recorded locations).

### 16.4 Dry run

Every check of §16.1 is made, every command is printed with its arguments, nothing is
changed. The result looks like a real run with "would free".

### 16.5 Admin operations

Built last. Until then, admin items are shown with their explanation and the exact command to
copy, and are never in a plan.

A separate signed helper, registered as a system daemon through the system's service
management, talking to the app over XPC. It:

- accepts calls only from the app (checks the caller's code signature and team);
- exposes named operations only, each with validated arguments. The list:
  `deleteLocalSnapshot(date)`, `thinLocalSnapshots(bytes)`, `clearSystemCaches()`
  (contents of `/Library/Caches`, minus a keep-list), `clearSystemLogs(olderThanDays)`,
  `removeUpdateLeftovers()`, `removePath(path)` restricted to a fixed set of prefixes;
- runs no shell and takes no command text;
- asks for the admin password once per operation batch, through the system's own dialog;
- applies the same Guard (compiled into it), and logs every call to the app's history.

Whether each of these operations really needs root is checked when it is built; any that
does not is moved to an ordinary `command`.

## 17. Working by itself

The app is running in the menu bar, so all of this is in-process timers.

### 17.1 Free-space samples

Every 5 minutes: free space of the data volume, one cheap system call, stored in
`free_samples` (one per 5 minutes for a week, then hourly, then daily). The menu bar shows
the latest. The forecast ("full in nine days", nice) is a straight line through the last
seven days, shown only when the trend is downward and the fit is reasonable.

### 17.2 Warnings

| Warning | Fires when | Says |
|---|---|---|
| Low space (must) | Free < the low mark; again at the critical mark | Free space, the three biggest growers since the last scan, "Open plan" |
| Fast growth (must) | Free space fell by more than 2 GB in 10 minutes or 10 GB in an hour | What grew, from a quick probe |
| Weekly report (nice) | Once a week after a scheduled scan | Free space, growth, what a plan would free |

The **quick probe** sizes a short list of known growers (temp folders, Docker's disk file,
build caches, `~/Library/Caches`, `~/.cache`, Downloads, AI tools' scratch folders, plus the
ten folders that grew most between the last two scans) and compares with the previous probe.
It takes seconds, not a scan.

Warnings are macOS notifications (must); a Telegram or Slack message (nice) posts the same
text to a webhook the user sets. Each warning is rate-limited (low space: once per mark per
day; growth: once per hour), and all can be paused from the menu.

### 17.3 User rules (must)

A rule = when + what + do.

- **When**: after every scan; on a schedule (daily, weekly); when free space is below the
  low mark.
- **What**: a selector over items: rule id, class, owner, path pattern, minimum size,
  unused for N days.
- **Do**: "add to a plan and notify me" (default), or "remove without asking".

"Remove without asking" is accepted only for items that are T0 by a built-in rule or by the
user's own "always fine" decision (so classes cache, build and download only), and each such rule is confirmed once when it is created,
with an example of what it would remove today. Everything else a rule selects lands in a
pending plan. Removals by a rule are in History, marked with the rule's name.

Examples shipped as templates, off by default: "scratch folders of finished AI sessions",
"dependencies of projects idle for 30 days", "Docker build cache weekly".

### 17.4 Other

- "Make room before a big job" (nice): a field "I need N GB" that opens the plan with that
  goal; nothing automatic.
- Per-folder policy (nice): never touch (the never list), always ask (forces T2), clean
  freely (an "always fine" decision by path).

## 18. Decisions the app remembers (must)

A decision has a scope and a kind.

- **Scope**: this item; every item of this rule ("all Android emulators"); everything of
  this owner; a path pattern. When the user presses Keep, the app offers the scopes that make
  sense, narrowest first.
- **Kind**: `keep` (not offered again; optional "ask me again in N months"); `always fine`
  (for items a rule or probe knows: T0 from now on for classes cache, build and download, T1
  for class state; not available for class personal, nor for candidates, identified or not); `ask later` (hidden from plans until a date).

Decisions are applied in §13.3, listed and removable in Settings, and given to the model as
context so it judges similar things the same way.

## 19. After a removal

- **Measure**: free space before the run and after each action.
- **Compare**: expected against measured, per action and in total.
- **Explain a gap** of more than 10% or 1 GB, from what the app can see: items are in the
  Trash and it was not emptied; a local snapshot made before the run still holds the blocks
  (name it and offer its removal); the files were clones; the container engine's disk file
  has not shrunk yet; purgeable space that the system counts differently.
- **Record**: every action in `history` with the verdict and evidence summary at the time.

"A check that a backup exists" (nice): before a personal file goes to the Trash, the card
shows whether Time Machine has a backup newer than the file, and whether the file is in a
cloud-synced folder. Informational only.

## 20. Settings and defaults

| Setting | Default |
|---|---|
| Free-space target | 15% of the disk, rounded to 10 GB; asked at first run |
| Low mark / critical mark | half the target / 10 GB |
| Stale project | idle 90 days |
| Old download | unchanged 90 days |
| Unused app | not opened 180 days |
| Unused emulator, simulator, model, session | 90 days |
| Unrecognised folders and files become candidates from | 500 MB |
| Evidence collected for items of at least | 100 MB |
| Tree shows folders of at least | 500 MB |
| AI: tool rounds per item | 8 |
| AI: candidates per scan | 40 |
| AI: token budget per scan | 2,000,000 input, 200,000 output; the scan stops identifying when reached |
| AI may read | anything it needs (secret gate always on) |
| Web lookups | off |
| Empty the plan's entries from the Trash at the end | off |
| Start at login, stay in the menu bar | asked at first run |
| Scheduled scan | off |

## 21. Distribution

- Signed with a Developer ID, hardened runtime, notarised, delivered as a disk image from
  the repository's releases. Requires an Apple Developer Program membership (§27).
- Not sandboxed. Entitlements are the minimum the bridge needs.
- Updates: an in-app updater that checks the releases feed and verifies signatures; the
  library is the builder's choice.
- The knowledge base ships inside the app and updates with it. A later version may fetch
  signed rule updates on their own.
- Full Disk Access is requested, never required.
- No analytics, no crash upload, no network calls except to the AI engine the user chose and
  the update feed.

## 22. Errors

- A tool that is missing, not running or too slow (every child process has a time limit)
  produces an item with a note, never a crash and never a guess.
- A path that cannot be read is recorded as unreadable and counted in "space the app cannot
  read".
- A removal that fails is reported with the system's message, skipped, and the run goes on.
- Every message says what went wrong and what the user can do.

## 23. Testing

The author's projects are built test-first; this one is too.

- **Engine** (`dart test`, no Flutter, no network, no real home): an in-memory disk, a fake
  process runner with recorded tool outputs, a fake clock, a fake platform.
- **Every rule** has a fixture tree and the items it must produce, including what it must
  not match.
- **Guard**: table tests for every entry of §16.1, plus generated paths (links, `..`,
  renamed parents, a link swapped in between plan and run) that must all be refused.
- **Secret gate**: a corpus of fake secrets of every shape that must never appear in a
  provider request; the test inspects the exact bytes sent.
- **Verdict**: the decision table of §13.3 as a table test; class limits.
- **Plan**: the goal solver on fixed item sets; pain ordering.
- **Executor**: on a temporary directory through the real file system; dry run equals real
  run in what it reports.
- **AI providers**: recorded transcripts replayed through a fake transport, including every
  stop reason, a malformed verdict, an evidence source that was never fetched, and text in a
  file that tries to give instructions.
- **Sizes**: on a real temporary tree with sparse files and hard links, the reader's totals
  equal `du`'s.
- **Screens**: widget tests for the plan (totals follow switches; T2 never ticked) and the
  card.
- By hand before each release: a dry run on a real home, read by a person.

## 24. Features and priorities

M must, N nice, S skip (not built). "Where" is the section that specifies it; "Stage" is §26.

**Understanding**

| Feature | P | Where | Stage |
|---|---|---|---|
| A plain-language card for every big item | M | §7.3, §11, §14 | 1 (rules), 3 (AI) |
| The owner of every file | M | §12.1 | 2 |
| What happens if it goes, and how to get it back | M | §11.1, §12.5 | 1 |
| A safety class on every item | M | §13.1 | 1 |
| Is it in use right now | M | §12.2 | 1 |
| When it was last really used | M | §12.3 | 2 |
| Files grouped into things | M | §6, §11 | 1 |
| "System Data" and the space macOS hides | M | §11.4 | 2 |
| It remembers your decisions | M | §18 | 2 |
| How sure it is | N | §14.6, §7.3 | 3 |
| Ask a question about any item | N | §7.3, §14.1 | 3 |
| It looks up unknown things on the web | N | §14.1, §14.3 | 3 |
| A short guide to the words | N | §7.7 | 5 |

**Developer tools**

| Feature | P | Where | Stage |
|---|---|---|---|
| Android emulators | M | §11.2 | 1 |
| Docker | M | §11.4 | 2 |
| Dependencies and build output inside projects | M | §11.3 | 1 |
| AI coding tools | M | §11.2 | 1 |
| iOS simulators and runtimes | M | §11.4 | 2 |
| Temp folders and crash dumps | M | §11.2 | 1 |
| Homebrew | M | §11.4 | 2 |
| Package manager caches | M | §11.2 | 1 |
| Virtual machine disks | N | §11.2 | 5 |
| Android SDK | N | §11.2 | 5 |
| Whole projects you left | N | §11.4 | 5 |
| Git weight | N | §11.4 | 5 |
| Old language versions | N | §11.2 | 5 |
| Xcode leftovers | N | §11.2 | 5 |
| IDE data | N | §11.2 | 5 |
| Local AI models | N | §11.2 | 5 |
| Local databases | N | §11.2 | 5 |

**Everyday files**

| Feature | P | Where | Stage |
|---|---|---|---|
| Downloads | M | §11.4 | 2 |
| Apps you do not open | M | §11.4 | 2 |
| Leftovers of apps already removed | M | §11.4 | 2 |
| Large and old files anywhere | M | §11.6 | 1 |
| The Trash, on every disk | M | §11.4 | 1 |
| App caches and logs | M | §11.4 | 1 |
| Exact duplicates; browser data; messenger media; screenshots and recordings; Mail and Messages attachments; iPhone backups and update files; files also in the cloud; move instead of delete; compress instead of delete | N | §11.4 | 5 |
| Media libraries and sound packs; similar photos; unused languages and code inside apps | S | — | — |

**macOS itself**

| Feature | P | Where | Stage |
|---|---|---|---|
| Snapshots | M | §11.4, §16.5 | 2 (list, explain), 5 (remove with admin) |
| Swap and the sleep image | M | §11.4 | 2 |
| Preboot and the other system volumes | M | §11.4 | 2 |
| Purgeable space; macOS installers and update leftovers; system logs and diagnostic reports; background helpers and login items | N | §11.4 | 5 |
| Spotlight index | S | — | — |

**Seeing and deciding**

| Feature | P | Where | Stage |
|---|---|---|---|
| The "Where the space is" tree | M | §7.2 | 1 |
| "Why is my disk full": the top ten | M | §7.2 | 1 (templates), 3 (AI) |
| "Free me 50 GB" | M | §15.2 | 1 |
| A plan screen | M | §7.4 | 1 |
| What grew since last time | M | §7.2, §8.5 | 2 |
| A map of the disk; free-space history and forecast; search and filter; preview and Reveal in Finder; everything from the keyboard; a menu bar meter; a report to keep or send (Markdown, JSON) | N | §7, §17.1 | 4 (menu bar), 5 (rest) |

**Working by itself**

| Feature | P | Where | Stage |
|---|---|---|---|
| Warn me when free space is low | M | §17.2 | 4 |
| Warn me when something grows fast | M | §17.2 | 4 |
| My own rules | M | §17.3 | 4 |
| macOS notifications | M | §17.2 | 4 |
| A weekly scan with a report; a policy per folder; make room before a big job; warnings in Telegram or Slack | N | §17 | 5 |
| A command and an MCP server for AI agents | N | §8.2 (engine kept separate so it can be added) | after 5 |
| Raycast, Alfred and Shortcuts actions | S | — | — |

**Safety**

| Feature | P | Where | Stage |
|---|---|---|---|
| Always show before removing | M | §15.3 | 1 |
| Never lose unpushed work | M | §12.4, §13.3, §16.1 | 1 |
| Never touch what a running program uses | M | §12.2, §16.1 | 1 |
| A never-touch list | M | §16.1 | 1 |
| The AI proposes, code decides | M | §13.3, §14.6 | 3 |
| No secrets leave the Mac | M | §14.5 | 3 |
| A history of everything removed | M | §7.5, §19 | 1 |
| A check after cleaning | M | §19 | 1 |
| A backup check for your own files | N | §19 | 5 |
| Rules and AI must agree before anything automatic | N | §13.3, §17.3 | 4 |

Stage 1 already contains the held check (§12.2), the git check (§12.4) and the Full Disk
Access check with its link to System Settings, because the Guard and the stage-1 rules need
them. Stage 2 adds owners, last use for everything, and the probes.

## 25. Left to the builder, and to verify while building

**The builder's choice**: state management and navigation in Flutter; the SQLite package;
plugins against hand-written Swift for each bridge method; the updater library; visual
design details within §7.0; the wording of the AI system prompt within §14.6; file names inside the
layout of §8.2; how worker isolates are pooled.

**To verify against the real system when the part is built** (the design depends on the
behaviour, not on these details):

1. Disk reading speed and correctness: `getattrlistbulk` through FFI on a home folder of
   several million files, against `du`. If FFI in isolates is too slow or unreliable, the
   reader moves into the Swift bridge behind the same interface.
   *Verified in stage 1: with 8 isolates it read a few million files about five times faster
   than `du`. The sizes of three large tool folders were equal to those of `du`. Sparse files
   and hard links are covered by tests. A whole scan with evidence takes about a minute.*
2. Every path marked ✱ in §11.2, on a real installation of that tool.
3. That the system's trash call returns the new location and that Finder's Put Back works
   for items trashed this way; if not, History's own Restore is the only way back and the
   card says so.
   *Stage 1: the call returns the new location, and Restore from History works. Finder's Put
   Back has not been tried, so the app names only its own Restore.*
4. Claude Code's non-interactive flags (JSON output, schema, disallowing tools, continuing a
   session) on the installed version.
5. Which admin operations of §16.5 really need root.
6. Whether a pruned Docker disk file shrinks by itself on current Docker Desktop, and the
   documented reclaim command.
7. `tmutil` and `diskutil` output formats on macOS 14 and later; snapshot sizes may not be
   available without root.
8. How reliably the system's last-used date is set for apps started from the command line or
   by other apps.
9. The Messages API fields used in §14.3 against the current documentation at build time.

## 26. Build order

Each stage ends with something usable; each is its own plan.

1. **Engine and first screens.** Disk reader, scan, tree, store, Guard, knowledge-base
   loader, the path rules of §11.2 marked M, project build output, candidates (§11.6), Trash,
   app caches and logs, the held check, the git check, the Full Disk Access check, verdict, plan with "Free me N GB", executor (delete, delete contents,
   trash), verification, history. Screens: overview (top ten from templates, tree), item
   card, plan, history, minimal settings.
   Things whose probe comes in stage 2 (Docker, simulators, Homebrew, apps, virtual machines,
   the Android SDK, local models) get explain-only rules here, so that none of them can appear
   as an unrecognised large file. "Keep" is the never-touch list until stage 2 brings scopes.
2. **Evidence and probes.** Owner and last use for everything; Docker, simulators,
   Homebrew, applications, orphans, downloads, snapshots and system volumes (explain);
   decisions; "What grew".
3. **AI.** Provider interface, tool loop, secret gate, Claude API, verdict checking and
   cache, top-ten summary, Ask; then Claude Code and the local model; web lookup.
4. **Working by itself.** Menu bar, login item, samples, warnings, quick probe,
   notifications, user rules.
5. **Product.** First run, light theme, privileged helper and admin operations,
   signing, notarisation, updates, then the "nice" features in the order the author picks.

## 27. Open questions for the author

1. **Apple Developer Program.** A public download needs a paid membership for signing and
   notarisation. Is there one, under which name? Until then builds run only on Macs that
   allow them by hand.
2. **Licence.** Open source under which licence? (MIT is the simplest; a copyleft licence
   keeps forks open.)
3. **Product name and bundle identifier.**

None of these blocks stages 1 to 4.

## 28. Prior art

What each existing tool taught this design:

- **CleanMyMac**: a hand-maintained safety database behind every scan, and user ignore
  lists. Here: the knowledge base and the never-touch list.
- **Pearcleaner, AppCleaner**: leftovers found by bundle ID and by name; ID matches are
  exact, name matches are guesses and must be shown as such. Here: §12.1 and orphans always
  T2.
- **DaisyDisk, GrandPerspective**: a map shows what is big, not what is safe. Here: the map
  is coloured by tier.
- **DevCleaner, Mole and similar developer cleaners**: per-tool catalogues, dry runs.
- **The 2026 AI cleaners** (PoofMac, Levo, DiskSpace AI and others): the model explains,
  the person approves, and the protections are in code where the model cannot change them.
  Here: §13.3 step 8, §14.5, §16.1.
- **`disk-cleanup`** (the author's earlier tool): the order "where the space is → what can go → the action",
  safe and review tiers, deleting what rebuilds and trashing what is the user's, sizes as
  disk blocks, never following links, tests on temporary homes with a fake runner and clock.
