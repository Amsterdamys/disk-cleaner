# Disk Cleaner

A macOS app that shows what fills your disk, explains each thing in plain words, and removes
only what you approve. It is made for people who develop software on a Mac.

**This is an early version.** Read a plan before you approve it, and keep a backup.

## What it does

- Reads the disk and sorts it by how easily things go: temporary files first, then what nobody used
  for a long time, what to check first, and what to leave alone. Within each, what is easy and big
  comes first.
- Names the big things: emulators, project dependencies, git worktrees, package caches, sessions of AI coding tools, temporary folders, apps, and what it does not recognise.
- Says for each one what it is, who it belongs to, whether it is in use, what happens if it goes
  and how to get it back.
- Prepares a plan that reaches the free space you want. You switch rows on or off, try a dry run,
  and approve.
- Checks every row again right before it goes. What changed, or is in use, is left alone.
- Keeps a history. What went to the Trash can be restored from there until the Trash is emptied.

| Mark | Meaning | In a plan |
|---|---|---|
| Safe to remove | Comes back by itself when it is needed | Switched on |
| Probably safe | Not used for a long time, and there is a way back | Switched on when the goal needs it |
| Check first | It can go, but you may miss it | Never switched on for you |
| Leave alone | In use, or work could be lost; the reason is shown | Not offered |

Docker, iOS simulators, Homebrew and apps are shown and explained, but not cleaned yet. There is
no AI in this version. The full design is in
[`docs/superpowers/specs`](docs/superpowers/specs/2026-12-25-disk-cleaner-design.md).

## What it never touches

Keys, passwords, mail, messages, photos and settings; macOS itself; folders in a cloud drive;
repositories with work that is not pushed; anything a running program has open; and every folder
on your own never-touch list. It sends nothing anywhere.

## Build and run

You need macOS 14 or later, Xcode and Flutter 3.47 or later.

```sh
flutter pub get
make run     # start it
make check   # analyze and test
make build   # build/macos/Build/Products/Release/Disk Cleaner.app
make check-app # build it, then test its scan process and a removal over folders made for it
```

`integration_test/` runs inside the real app and touches only folders it makes itself:
`flutter test integration_test -d macos`.

`dart run tool/report.dart --free 40` prints what the app would say, without a window. It has no
code to remove anything.

## Full Disk Access

Without it the app works, but macOS keeps some folders closed (the Trash, the data of other apps)
and asks about others one after another. To allow it: System Settings → Privacy & Security → Full
Disk Access → switch on Disk Cleaner, then start the app again.
