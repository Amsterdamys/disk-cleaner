# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Stack

Flutter and Dart (the author's decision). A macOS desktop app with a window and a menu bar
icon, not a website: "web" above is the closest platform value and means desktop-class
screens, pointer and keyboard. A small Swift bridge covers what only macOS can do.

## Users

People who develop software on a Mac whose disk keeps filling up and who cannot tell what is
safe to remove. Confirmed first moment to serve: the emergency. A build, a download or a
container pull has just failed because the disk is full; they want space back in minutes and
want to read as little as possible, without making a mistake they will regret.

Secondary moments, same people: understanding what all the big things are before deciding,
and a routine look at what grew.

## Product Purpose

Disk Cleaner (working name) shows what fills the disk as things a person recognises, explains
each one (what it is, who owns it, whether it is in use, what removing it costs, how to get it
back), and prepares a plan the person approves. Success: in the emergency, the person sees in
seconds what holds the space and frees it with one approval they trust.

## Positioning

Classic cleaners find caches. On a developer's Mac the space is held by tool state: emulator
disks, a container engine's disk file, simulator runtimes, dependency folders, AI tools'
scratch data. Disk Cleaner names an owner and a consequence for every big item before anything
is proposed, and an AI identifies what no rule knows. The AI only proposes; limits written in
code decide what may be removed.

## Operating Context

Opened from the menu bar or the Dock, usually beside an editor and a terminal, often right
after an out-of-space error. Three screens carry the product: the overview of what fills the
disk, the result of an analysis or search (items with their explanations), and the review
before anything is removed. Removal is split: things that rebuild are deleted, the person's
own files and app state go to the Trash.

## Capabilities and Constraints

- The full specification is `docs/superpowers/specs/2026-12-25-disk-cleaner-design.md`.
- Terms with a fixed meaning: item, owner, class (cache, build, download, state, personal,
  system, unknown), tier (safe, likely fine, your call, not offered), plan, evidence.
- Green, amber and blue are reserved for how easily things go: safe or temporary, likely fine or long unused, your call.
- Nothing is removed that the person did not see and approve.
- Works with no AI (rules only); with AI, verdicts show their evidence and confidence.
- Undecided: the product name, the licence, the bundle identifier.

## Brand Commitments

Working name "Disk Cleaner". Settled by the author on 2026-12-25: the familiar look of Mac
cleaner apps (a dark violet window, one ring and one large button per screen, rounded cards),
as drawn in `docs/design/reference.html`. Six other directions were drawn and rejected: pilot's
checklist, airport signs, true-size tiles, heavy words, mountain lines, two sides. The bar for
polish is CleanMyMac and DaisyDisk (picked for the author, who did not know the candidates).

Confirmed by the author as wrong for this product, even
if polished: alarm and pressure (red gauges, "your Mac is at risk"); a look only engineers can
read (terminal look, paths and jargon first); cute or game-like (mascots, confetti, scores);
dense like a spreadsheet (everything at once, tables first, little guidance).

## Evidence on Hand

- The specification above, including text sketches of the overview, the item card and the plan.
- Realistic example figures (synthetic, not from any one Mac): Docker 64 GB, Android emulators
  37 GB, project dependencies 29 GB, swap 12 GB; a plan that frees 33 GB of a 42 GB goal.
- No logo, no icon, no screenshots, no users' quotes. None may be invented as real.

## Product Principles

1. Explain before proposing: every row says what the thing is in plain words.
2. The person decides; the app prepares.
3. Honest about uncertainty: a guess is shown as a guess, with what it rests on.
4. Calm in an emergency: the fastest safe path first, no pressure.
5. Every removal has a stated cost and a stated way back.
