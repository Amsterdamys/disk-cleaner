/// The vocabulary of the engine: classes, tiers, methods.
library;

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
