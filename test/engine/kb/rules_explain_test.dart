import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/kb.dart';

void main() {
  const places = [
    '/h/Library/Containers/com.docker.docker',
    '/h/.orbstack',
    '/h/Library/Group Containers/HUAQ24HBR6.dev.orbstack',
    '/h/.colima',
    '/h/.lima',
    '/h/Library/Developer/CoreSimulator/Devices',
    '/opt/homebrew',
    '/usr/local/Homebrew',
    '/Applications/Editor.app',
    '/h/Applications/Other.app',
    '/h/Library/Android/sdk',
    '/h/Library/Application Support/Claude/vm_bundles',
    '/h/Parallels/win.pvm',
    '/h/VirtualBox VMs/linux',
    '/h/Library/Containers/com.utmapp.UTM',
    '/h/.ollama/models',
    '/h/.lmstudio',
    '/h/.cache/huggingface',
    '/h/.rustup',
    '/h/.nvm',
    '/h/.pyenv',
  ];

  test('what a later stage cleans is named now and has no action', () async {
    final d = FakeDisk();
    for (final p in places) {
      d.file('$p/x', 5 * mb);
    }
    final m = await matchAll(d);
    expect(m.values.expand((p) => p).toSet(), places.toSet());
    for (final id in m.keys) {
      final r = rule(id);
      expect(r.actions, isEmpty, reason: id);
      expect(r.tier.base, Tier.notOffered, reason: id);
      expect(
        r.consequence,
        endsWith('Disk Cleaner will be able to clean this in a later version.'),
      );
    }
  });

  test('known things have a name', () async {
    final d = FakeDisk();
    for (final p in [
      '/h/.npm/_npx/a/x', '/h/.local/share/mise/installs/go/x', '/h/.dartServer/a/x', //
      '/h/.cache/codex-runtimes/a/x',
    ]) {
      d.file(p, 2 * mb);
    }
    d.file('/h/java_error_in_someide.hprof', 600 * mb);
    final m = await matchAll(d);
    expect(
      m.keys,
      containsAll([
        'npm.npx',
        'toolchain.mise',
        'dart.analysis',
        'ai.codex.runtime',
        'crash.jetbrains',
      ]),
    );
  });
}
