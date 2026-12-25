import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/kb.dart';

void main() {
  const places = {
    'sim.caches': ['/h/Library/Developer/CoreSimulator/Caches'],
    'gradle.caches': ['/h/.gradle/caches', '/h/.gradle/wrapper/dists'],
    'maven.repo': ['/h/.m2/repository'],
    'npm.cache': ['/h/.npm/_cacache'],
    'pnpm.store': ['/h/Library/pnpm/store'],
    'yarn.cache': ['/h/Library/Caches/Yarn', '/h/.yarn/berry/cache'],
    'bun.cache': ['/h/.bun/install/cache'],
    'pip.cache': ['/h/Library/Caches/pip'],
    'uv.cache': ['/h/.cache/uv'],
    'poetry.cache': ['/h/Library/Caches/pypoetry/cache', '/h/Library/Caches/pypoetry/artifacts'],
    'go.modcache': ['/h/go/pkg/mod'],
    'go.buildcache': ['/h/Library/Caches/go-build'],
    'cargo.registry': ['/h/.cargo/registry', '/h/.cargo/git'],
    'cocoapods.cache': ['/h/Library/Caches/CocoaPods'],
    'composer.cache': ['/h/Library/Caches/composer'],
    'pub.cache': ['/h/.pub-cache/hosted', '/h/.pub-cache/hosted-hashes', '/h/.pub-cache/git'],
    'user.cache.known': ['/h/.cache/pip', '/h/.cache/go-build', '/h/.cache/gh'],
  };

  test('every package cache is found, in its own place only', () async {
    final d = FakeDisk();
    for (final p in places.values.expand((p) => p)) {
      d.file('$p/x', 5 * mb);
    }
    d
      ..file('/h/.npm/_logs/x', 5 * mb)
      ..file('/h/.cargo/bin/x', 5 * mb)
      ..file('/h/.pub-cache/bin/tool', 5 * mb)
      ..file('/h/.pub-cache/global_packages/tool/x', 5 * mb)
      ..file('/h/go/bin/x', 5 * mb);
    final m = await matchAll(d);
    expect(m.map((k, v) => MapEntry(k, v.toSet())), places.map((k, v) => MapEntry(k, v.toSet())));
    for (final id in places.keys) {
      final r = rule(id);
      expect(r.tier.base, Tier.t0, reason: id);
      expect(r.cls.replaceable, isTrue, reason: id);
      expect(r.actions.single.method, Method.deleteContents, reason: id);
      expect(r.restore.dataLost, isFalse, reason: id);
    }
  });

  test('an unknown folder in ~/.cache only when it is marked as a cache', () async {
    final m = await matchAll(
      FakeDisk()
        ..file('/h/.cache/marked/CACHEDIR.TAG', 100)
        ..file('/h/.cache/marked/x', 5 * mb)
        ..file('/h/.cache/unmarked/x', 5 * mb),
    );
    expect(m, {
      'user.cache': ['/h/.cache/marked'],
    });
  });
}
