import 'package:disk_cleaner/engine/guard/decompose.dart';
import 'package:disk_cleaner/engine/guard/guard.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/kb/paths.dart';
import 'package:flutter_test/flutter_test.dart';

const tmp = '/private/var/folders/ab/cd/T';
const cache = '/private/var/folders/ab/cd/C';
const appData = '/h/Library/Application Support/dev.diskcleaner.app';

const paths = UserPaths(home: '/h', temp: tmp, cache: cache, uid: 501, variables: {'~': '/h'});

Guard guard([List<String> never = const []]) => Guard(paths, appData: appData, neverTouch: never);

void main() {
  const refused = [
    '/',
    '/System',
    '/System/Library/x',
    '/usr',
    '/usr/bin/git',
    '/bin/ls',
    '/etc/hosts',
    '/private/etc/hosts',
    '/private',
    '/private/var',
    '/private/tmp',
    '/tmp',
    '/tmp/x',
    '/var/x',
    '/Library',
    '/Library/Caches/x',
    '/Library/Big',
    '/opt/homebrew/Cellar/x',
    '/usr/local/x',
    '/private/var/log/x',
    '/private/var/folders',
    '/private/var/folders/ab/cd',
    tmp,
    cache,
    '/private/var/folders/zz/other/T/x',
    '/Volumes',
    '/Volumes/Disk',
    '/Volumes/Disk/x',
    '/Users',
    '/Users/other',
    '/Users/other/x',
    '/Users/Shared/x',
    '/Applications',
    '/cores',
    '/Applications/Editor.app/Contents',
    '/Applications/file.txt',
    '/h',
    '/h/',
    '/h/Library',
    '/h/Library/Caches',
    '/h/Library/Application Support',
    '/h/Library/Containers',
    '/h/Library/Developer',
    '/h/Applications',
    '/h/Documents',
    '/h/DOCUMENTS',
    '/h/Desktop',
    '/h/Pictures',
    '/h/Movies',
    '/h/Music',
    '/h/Downloads',
    '/h/Pictures/Photos Library.photoslibrary',
    '/h/Pictures/Photos Library.photoslibrary/originals/1.heic',
    '/h/Music/Music/Library.musiclibrary/x',
    '/h/Documents/Old.photoslibrary',
    '/h/Library/Mail',
    '/h/Library/Mail/V10',
    '/h/Library/Messages/chat.db',
    '/h/Library/Mobile Documents',
    '/h/Library/CloudStorage',
    '/h/Library/CloudStorage/Drive',
    '/h/Library/Mobile Documents/com~apple~CloudDocs',
    '/h/.ssh',
    '/h/.ssh/id_x',
    '/h/.SSH/id_x',
    '/h/.gnupg/x',
    '/h/.aws/x',
    '/h/.kube/x',
    '/h/.config',
    '/h/Library/Keychains/x',
    '/h/Library/Group Containers/2BUA8C4S2C.com.1password/x',
    '/h/Library/Application Support/Bitwarden/data.json',
    '/h/.password-store/x',
    '/h/.zshrc',
    '/h/.bash_profile',
    '/h/.gitconfig',
    '/h/.Trash',
    '/h/code/../.ssh/id_x',
    '/h/code/../../h',
    '/h/./.ssh',
    '//h/.ssh',
    'h/relative',
    '',
    '~',
    appData,
    '$appData/store.db',
  ];

  for (final path in refused) {
    test('refuses "$path"', () {
      for (final m in [Method.trash, Method.delete, Method.deleteContents]) {
        final d = guard().check(path, m);
        expect(d.allowed, isFalse, reason: m.name);
        expect(d.reason, isNotEmpty);
      }
    });
  }

  const allowed = [
    '/h/code/app/node_modules',
    '/h/Documents/code/app/node_modules',
    '/h/Downloads/x.dmg',
    '/h/Library/Caches/com.example',
    '/h/.android/avd/phone.avd',
    '/private/tmp/x',
    '$tmp/x',
    '$cache/com.example',
    '/h/.config/tool/cache',
    '/h/Library/Application Support/Code/Cache',
    '/h/.cache/uv',
    '/h/.npm/_cacache',
    '/h/go/pkg/mod',
    '/h/Library/Logs/DiagnosticReports',
    '/h/Library/Developer/CoreSimulator/Caches',
    '/h/Desktop/old.zip',
    '/h/.zshrc-notes/x',
    '/h/.pub-cache',
  ];

  for (final path in allowed) {
    test('allows "$path"', () {
      final d = guard().check(path, Method.trash);
      expect(d.allowed, isTrue, reason: d.reason);
    });
  }

  test('emptying a folder is allowed for the known cache folders, not for containers', () {
    expect(guard().check('/h/Library/Caches/pip', Method.deleteContents).allowed, isTrue);
    expect(guard().check('/h/Library/Caches', Method.deleteContents).allowed, isFalse);
  });

  test('apps and core dumps', () {
    expect(guard().check('/Applications/Editor.app', Method.trash).allowed, isTrue);
    expect(guard().check('/Applications/Editor.app', Method.delete).allowed, isFalse);
    expect(guard().check('/h/Applications/Editor.app', Method.trash).allowed, isTrue);
    expect(guard().check('/cores/core.1', Method.delete).allowed, isTrue);
  });

  test('in a synced folder only what rebuilds itself, by delete', () {
    const f = '/h/Library/Mobile Documents/com~apple~CloudDocs/app/node_modules';
    expect(guard().check(f, Method.delete).allowed, isTrue);
    expect(guard().check(f, Method.trash).allowed, isFalse);
    expect(guard().isCloud(f), isTrue);
    expect(guard().isCloud('/h/Library/CloudStorage/Drive/x'), isTrue);
    expect(guard().isCloud('/h/code'), isFalse);
  });

  test('emptyTrash is allowed on Trash folders and nothing else', () {
    expect(guard().check('/h/.Trash', Method.emptyTrash).allowed, isTrue);
    expect(guard().check('/Volumes/D/.Trashes/501', Method.emptyTrash).allowed, isTrue);
    for (final p in [
      '/Volumes/D/.Trashes/502',
      '/Volumes/D/.Trashes',
      '/h/x',
      '/',
      '/h/.Trash/x',
    ]) {
      expect(guard().check(p, Method.emptyTrash).allowed, isFalse, reason: p);
    }
  });

  test('an entry of the Trash is known as one', () {
    expect(guard().isTrashEntry('/h/.Trash/x'), isTrue);
    expect(guard().isTrashEntry('/Volumes/D/.Trashes/501/x'), isTrue);
    for (final p in ['/h/.Trash', '/h/x', '/h/.Trash/../x']) {
      expect(guard().isTrashEntry(p), isFalse, reason: p);
    }
  });

  test('none is never a removal', () {
    expect(guard().check('/h/code/x', Method.none).allowed, isFalse);
  });

  test('never touch covers the path, what is inside and what holds it', () {
    final g = guard(['/h/code/École']);
    for (final p in [
      '/h/code/École',
      '/h/code/E\u0301cole',
      '/h/code/école/node_modules',
      '/h/code',
    ]) {
      expect(g.check(p, Method.delete).allowed, isFalse, reason: p);
    }
    expect(g.check('/h/code/other', Method.delete).allowed, isTrue);
    expect(g.check('/h/code/École 2', Method.delete).allowed, isTrue);
  });

  test('containers and personal areas', () {
    final g = guard();
    for (final p in [
      '/h',
      '/h/Library',
      '/h/Library/Caches',
      '/h/Documents',
      '/private/tmp',
      tmp,
    ]) {
      expect(g.isContainer(p), isTrue, reason: p);
    }
    expect(g.isContainer('/h/code'), isFalse);
    expect(g.isPersonalArea('/h/Documents/x'), isTrue);
    expect(g.isPersonalArea('/h/pictures/x/y'), isTrue);
    expect(g.isPersonalArea('/h/code/x'), isFalse);
  });

  test('Japanese and Korean names match in both spellings', () {
    for (final (one, parts) in [
      ('\u304C', '\u304B\u3099'), ('\u30D1', '\u30CF\u309A'), //
      ('\uAC00', '\u1100\u1161'), ('\uD55C', '\u1112\u1161\u11AB'),
    ]) {
      expect(foldName(one), foldName(parts));
    }
  });
}
