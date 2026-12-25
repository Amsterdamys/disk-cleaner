class RunningApp {
  const RunningApp(this.bundleId, this.name);
  final String bundleId, name;
}

/// The running app that a cache or log folder called [entryName] belongs to.
RunningApp? runningOwner(String entryName, List<RunningApp> apps) {
  final entry = entryName.toLowerCase();
  for (final a in apps) {
    final id = a.bundleId.toLowerCase();
    if (id.isNotEmpty && (entry == id || entry.startsWith('$id.'))) return a;
    if (a.name.isNotEmpty && entry == a.name.toLowerCase()) return a;
  }
  // A maker's folder, such as Google, may belong to any of its apps.
  for (final a in apps) {
    final id = a.bundleId.toLowerCase().split('.');
    if (id.length > 2 && id[1] == entry) return a;
    if (a.name.toLowerCase().startsWith('$entry ')) return a;
  }
  return null;
}
