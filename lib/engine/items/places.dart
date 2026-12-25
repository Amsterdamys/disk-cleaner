/// What the place of an unknown thing says about it.
class Place {
  const Place({
    required this.category,
    required this.title,
    required this.owner,
    required this.what,
    required this.consequence,
    this.refusal,
  });

  final String category, title, owner, what, consequence;
  final String? refusal;
}

const _yours = {'Documents', 'Desktop', 'Pictures', 'Movies', 'Music', 'Public'};

/// Folders in which people keep their projects: not worth naming.
const _shelves = {'www', 'code', 'projects', 'src', 'dev', 'work', 'repos', 'git', 'sites'};

const _ofMacos = {
  '/private/var/vm': 'Memory that macOS keeps on the disk',
  '/private/var/db': 'Databases of macOS',
  '/private/var/folders': 'Working files of apps and macOS',
  '/Library/Updates': 'macOS updates',
  '/Library/Developer': 'Apple tools for developers',
};

Place placeOf(String path, String home, {required bool folder}) {
  final kind = folder ? 'folder' : 'file';
  final name = path.split('/').last;
  if (!path.startsWith('$home/')) {
    final known = _ofMacos.entries.where((e) => '$path/'.startsWith('${e.key}/')).firstOrNull;
    return Place(
      category: 'macOS',
      title: known?.value ?? 'Shared by all users: $name',
      owner: 'macOS',
      what: 'Belongs to macOS, or to a program that is installed for every user of this Mac.',
      consequence: 'Something may stop working, so it is not offered.',
    );
  }

  final parts = path.substring(home.length + 1).split('/');
  final first = parts.first;
  if (parts.length > 1 && first == 'Downloads')
    return Place(
      category: 'Downloads',
      title: name,
      owner: 'You',
      what: 'A $kind in your Downloads.',
      consequence:
          'It is gone from Downloads. If you need it again, you have to download it again.',
    );
  if (_yours.contains(first))
    return Place(
      category: 'Your files',
      title: name,
      owner: 'You',
      what: 'Your own $kind in $first.',
      consequence: 'These are your own files. Look inside before you decide.',
    );

  final app = _appOf(parts);
  if (app != null) {
    final (owner, tail) = app;
    if (owner.startsWith('com.apple.'))
      return Place(
        category: 'macOS',
        title: 'Files of macOS: ${_appName(owner)}',
        owner: 'macOS',
        what: 'Files that a part of macOS keeps.',
        consequence: 'macOS looks after them itself, so they are not offered.',
        refusal: 'a part of macOS keeps it',
      );
    final who = _appName(owner);
    final what = tail.isEmpty || const {'Data', 'data', 'Library'}.contains(name)
        ? null
        : _plain(name);
    return Place(
      category: 'App data',
      title: 'Data of $who${what == null ? '' : ': $what'}',
      owner: who,
      what:
          'Files that “$who” keeps for itself. They can be settings and history, or things it '
          'downloaded.',
      consequence: '“$who” may forget your settings, sign you out, or download things again.',
    );
  }

  final shelf = parts.length > 2 && _shelves.contains(first.toLowerCase());
  final top = parts[shelf ? 1 : 0];
  final here = parts.length == (shelf ? 2 : 1);
  return Place(
    category: 'Unrecognised',
    title: here ? name : '${_plain(name)} in $top',
    owner: here ? 'Unknown' : top,
    what: here
        ? 'A $kind in your home folder that this app does not know.'
        : 'A $kind in “$top” that this app does not know.',
    consequence: 'Unknown. Look inside before you decide.',
  );
}

/// The app or tool whose folder this is, and the path inside it.
(String, List<String>)? _appOf(List<String> parts) {
  final at = switch (parts) {
    ['Library', 'Application Support' || 'Containers' || 'Group Containers' || 'Caches', _, ...] =>
      2,
    ['.local', 'share' || 'state', _, ...] => 2,
    ['.cache' || '.config', _, ...] => 1,
    [final f, ...] when f.length > 1 && f.startsWith('.') => 0,
    _ => null,
  };
  return at == null ? null : (parts[at], parts.sublist(at + 1));
}

/// "com.pear.PearNotes" as "PearNotes", ".pear" as "pear".
String _appName(String owner) {
  final name = owner.startsWith('.') ? owner.substring(1) : owner;
  final parts = name.split('.');
  return parts.length > 2 ? parts.last : name;
}

String _plain(String name) => switch (name) {
  'site-packages' => 'Python packages',
  'node_modules' => 'Node packages',
  _ => name.replaceAll('_', ' '),
};
