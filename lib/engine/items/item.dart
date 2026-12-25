/// The vocabulary of the engine: classes, tiers, methods.
library;

import '../kb/rule.dart';

/// What kind of thing an item is.
enum ItemClass {
  cache,
  build,
  download,
  state,
  personal,
  system,
  unknown;

  /// Rebuilds or downloads itself, so it may be deleted for good.
  bool get replaceable => this == cache || this == build || this == download;
}

/// How sure we are that it can go.
enum Tier { t0, t1, t2, notOffered }

/// How something is removed.
enum Method { delete, deleteContents, trash, emptyTrash, none }

/// The fixed list of categories (design §11.5).
const categories = [
  'Docker',
  'Android emulators and SDK',
  'iOS simulators',
  'Project dependencies and build output',
  'Package manager caches',
  'Language versions',
  'AI coding tools',
  'Virtual machines',
  'Local AI models',
  'IDE data',
  'Homebrew',
  'Apps',
  'App caches and logs',
  'Leftovers of removed apps',
  'Downloads',
  'Trash',
  'Temp and crash files',
  'macOS',
  'Projects',
  'Unrecognised',
];

/// Something known about an item, and how we know it.
class Evidence {
  const Evidence(this.fact, this.source);
  final String fact, source;
}

class ItemAction {
  const ItemAction({
    required this.id,
    required this.label,
    required this.method,
    required this.paths,
    required this.bytes,
    this.keep = const [],
    this.sizes = const {},
  });

  final String id, label;
  final Method method;

  /// Full paths, each removed on its own.
  final List<String> paths;

  /// Names that stay wherever they are found inside.
  final List<String> keep;
  final int bytes;

  /// What each folder measured in the scan, hard links counted every time.
  final Map<String, int> sizes;
}

class Item {
  const Item({
    required this.id,
    required this.ruleId,
    required this.title,
    required this.category,
    required this.ownerName,
    required this.what,
    required this.consequence,
    required this.cls,
    required this.paths,
    required this.bytes,
    required this.actions,
    required this.restore,
    required this.tier,
    this.lastUsed,
    this.held = const HeldBy(),
    this.lockFile,
    this.candidate = false,
    this.checkGit = false,
    this.ownedByUser = true,
    this.ownerRunningName,
    this.evidence = const [],
  });

  /// Stable between scans: rule id and first path, with the home folder as `~`.
  final String id;
  final String ruleId, title, category, ownerName, what, consequence;
  final ItemClass cls;
  final List<String> paths;
  final int bytes;
  final List<ItemAction> actions;
  final RestoreInfo restore;
  final TierRule tier;
  final DateTime? lastUsed;
  final HeldBy held;

  /// A lock file of its owner that exists right now.
  final String? lockFile;

  /// No rule knows it.
  final bool candidate;
  final bool checkGit, ownedByUser;

  /// The app it belongs to, when that is running.
  final String? ownerRunningName;
  final List<Evidence> evidence;
}
