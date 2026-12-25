import '../items/item.dart';
import '../kb/paths.dart';
import 'decompose.dart';

class GuardDecision {
  const GuardDecision.yes() : allowed = true, reason = '';
  const GuardDecision.no(this.reason) : allowed = false;
  final bool allowed;

  /// Why not, in plain words; empty when allowed.
  final String reason;
}

/// Says for a path and a method whether removal is ever allowed. It looks at the text of
/// the path only, and takes nothing from rules or models: only the user's never-touch list.
class Guard {
  Guard(this.paths, {required String appData, List<String> neverTouch = const []}) {
    _home = foldName(paths.home);
    _temps = [
      for (final t in [paths.temp, paths.cache])
        if (t.isNotEmpty) foldName(t),
    ];
    _never = [
      for (final n in _neverInHome) ('$_home/$n', 'protected: keys, passwords, mail or settings'),
      (foldName(appData), 'the data of this app'),
      for (final n in neverTouch) (foldName(_trim(n)), 'you chose to never touch it'),
    ];
    _whole = {
      _home, ..._temps, '/private/tmp', '/cores', //
      for (final n in _wholeInHome) '$_home/$n',
    };
  }

  final UserPaths paths;
  late final String _home;
  late final List<String> _temps;
  late final List<(String, String)> _never;
  late final Set<String> _whole;

  /// Never removed, nor anything inside. Lower case.
  static const _neverInHome = [
    '.ssh', '.gnupg', '.aws', '.kube', '.password-store', '.netrc', '.git-credentials', //
    '.gitconfig', '.npmrc', '.pypirc', '.trash',
    '.zshrc', '.zshenv', '.zprofile', '.zlogin', '.zsh_history', '.bashrc', '.bash_profile',
    '.bash_history', '.profile', '.inputrc',
    'library/keychains', 'library/mail', 'library/messages', 'library/calendars',
    'library/application support/addressbook', 'library/notes',
  ];

  /// May be cleaned inside, never removed or emptied as a whole.
  static const _wholeInHome = [
    'library', '.config', '.local', '.local/share', '.cache', 'applications', //
    'documents', 'desktop', 'downloads', 'pictures', 'movies', 'music', 'public',
  ];

  static const _personal = ['documents', 'desktop', 'pictures', 'movies', 'music'];

  static final _mediaLibrary = RegExp(
    r'\.(photoslibrary|photolibrary|migratedphotolibrary|aplibrary|musiclibrary|tvlibrary'
    r'|imovielibrary|fcpbundle|theater)$',
  );

  static final _passwords = RegExp(
    '1password|bitwarden|keepass|lastpass|dashlane|enpass|strongbox|protonpass|proton pass',
  );

  static String _trim(String path) {
    var p = path.trim().replaceAll(RegExp('/+'), '/');
    while (p.length > 1 && p.endsWith('/')) {
      p = p.substring(0, p.length - 1);
    }
    return p;
  }

  /// Null when the path is not a plain absolute path.
  static String? _normal(String path) {
    if (!path.startsWith('/') || path.contains('\u0000')) return null;
    final p = _trim(path);
    if (p.split('/').any((s) => s == '.' || s == '..')) return null;
    return foldName(p);
  }

  static bool _inside(String path, String folder) => path.startsWith('$folder/');

  GuardDecision check(String path, Method method) {
    final p = _normal(path);
    if (p == null) return const GuardDecision.no('not a full path');
    if (method == Method.none) return const GuardDecision.no('explained only');
    if (method == Method.emptyTrash) {
      return _isTrash(p)
          ? const GuardDecision.yes()
          : const GuardDecision.no('not a Trash folder of yours');
    }

    for (final (never, reason) in _never) {
      if (p == never || _inside(p, never) || _inside(never, p)) return GuardDecision.no(reason);
    }
    if (_isWhole(p)) return const GuardDecision.no('a main folder: only things inside it can go');

    final parts = p.split('/');
    if (parts.any(_mediaLibrary.hasMatch))
      return const GuardDecision.no('a photo, music or film library');

    if (_inside(p, _home)) {
      if (_inside(p, '$_home/library') && parts.any(_passwords.hasMatch))
        return const GuardDecision.no('data of a password manager');
      if (_isCloud(p) && method == Method.trash)
        return const GuardDecision.no('synced: removing it here removes it on every device');
      return const GuardDecision.yes();
    }
    if (_inside(p, '/private/tmp') || _temps.any((t) => _inside(p, t)))
      return const GuardDecision.yes();
    if (_inside(p, '/cores') && parts.length == 3) return const GuardDecision.yes();
    if (_inside(p, '/applications') && parts.length == 3 && p.endsWith('.app')) {
      return method == Method.trash
          ? const GuardDecision.yes()
          : const GuardDecision.no('apps only go to the Trash');
    }
    return const GuardDecision.no('outside the places this app may clean');
  }

  bool _isWhole(String p) {
    if (_whole.contains(p) || _inside(_home, p)) return true;
    // ~/Library/Caches, ~/Library/Application Support, …; one synced drive or app folder.
    for (final (folder, depth) in [
      ('$_home/library', 1),
      ('$_home/library/mobile documents', 1),
      ('$_home/library/cloudstorage', 1),
    ]) {
      if (_inside(p, folder) && p.substring(folder.length + 1).split('/').length <= depth)
        return true;
    }
    return false;
  }

  /// May be looked into, but never removed as a whole.
  bool isContainer(String path) {
    final p = _normal(path);
    return p == null || _isWhole(p);
  }

  bool isPersonalArea(String path) {
    final p = _normal(path);
    return p != null && _personal.any((n) => p == '$_home/$n' || _inside(p, '$_home/$n'));
  }

  bool _isCloud(String p) =>
      _inside(p, '$_home/library/mobile documents') || _inside(p, '$_home/library/cloudstorage');

  bool isCloud(String path) {
    final p = _normal(path);
    return p != null && _isCloud(p);
  }

  bool _isTrash(String p) =>
      p == '$_home/.trash' || RegExp('^/volumes/[^/]+/\\.trashes/${paths.uid}\$').hasMatch(p);

  /// Something directly in one of the user's Trash folders.
  bool isTrashEntry(String path) {
    final p = _normal(path);
    return p != null && p.lastIndexOf('/') > 0 && _isTrash(p.substring(0, p.lastIndexOf('/')));
  }
}
