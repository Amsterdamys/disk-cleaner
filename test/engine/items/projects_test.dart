import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/platform/process_runner.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/kb.dart';
import '../../support/recognise.dart';

const shop = '/h/code/shop';

FakeDisk repo({int days = 100}) {
  final d = FakeDisk();
  for (final f in ['.git/HEAD', '.git/index', 'package.json']) {
    d.file('$shop/$f', 100, modified: daysAgo(days));
  }
  return d;
}

void main() {
  test('one build item per project', () async {
    final d = repo()
      ..file('$shop/node_modules/a/x', 1 * gb)
      ..file('$shop/.next/x', 1 * gb)
      ..file('$shop/web/package.json', 100)
      ..file('$shop/web/node_modules/b/x', 1 * gb)
      ..file('$shop/src/data', 2 * gb);
    final git = FakeGit();
    final items = await recogniseOn(d, run: git);
    final b = items.byRule('project.build');
    expect(b.title, 'shop: dependencies and build output');
    expect(
      b.paths,
      unorderedEquals(['$shop/node_modules', '$shop/.next', '$shop/web/node_modules']),
    );
    expect(b.bytes, 3 * gb);
    expect(b.cls, ItemClass.build);
    expect(b.actions.single.method, Method.delete);
    expect(b.restore.text, contains('npm install'));
    expect(git.asked, 1);
  });

  test('the rest of a project is explain-only and personal', () async {
    final items = await recogniseOn(repo()..file('$shop/src/data', 2 * gb));
    final s = items.byRule('project.source');
    expect([s.cls, s.actions, s.bytes], [ItemClass.personal, isEmpty, 2 * gb + 300]);
    expect(s.title, 'shop: source and data');
    expect(items, hasLength(1));
  });

  test('a tracked vendor folder is not build output', () async {
    final d = repo()
      ..file('$shop/vendor/x', 1 * gb)
      ..file('$shop/dist/x', 1 * gb);
    final items = await recogniseOn(d, run: FakeGit(tracked: {'$shop/vendor'}));
    expect(items.byRule('project.build').paths, ['$shop/dist']);
    expect(items.byRule('project.source').bytes, 1 * gb + 300);
  });

  test('in a project without a repository, dist and vendor are left alone', () async {
    final items = await recogniseOn(
      FakeDisk()
        ..file('$shop/package.json', 100)
        ..file('$shop/dist/x', 1 * gb)
        ..file('$shop/node_modules/x', 1 * gb),
    );
    expect(items.byRule('project.build').paths, ['$shop/node_modules']);
  });

  test('when git cannot answer, nothing in a repository is build output', () async {
    final items = await recogniseOn(
      repo()..file('$shop/node_modules/x', 1 * gb),
      run: FakeProcessRunner(),
    );
    expect(items.hasRule('project.build'), isFalse);
  });

  test('what sits inside a match or an app is skipped', () async {
    final items = await recogniseOn(
      repo()
        ..file('$shop/node_modules/a/package.json', 100)
        ..file('$shop/node_modules/a/node_modules/x', 1 * gb)
        ..file('$shop/Demo.app/Contents/package.json', 100)
        ..file('$shop/Demo.app/Contents/node_modules/x', 1 * gb),
    );
    expect(items.byRule('project.build').paths, ['$shop/node_modules']);
  });

  test('a folder of the right name without its marker is not build output', () async {
    final items = await recogniseOn(
      repo()
        ..file('$shop/target/x', 1 * gb)
        ..file('$shop/.venv/x', 1 * gb),
    );
    expect(items.hasRule('project.build'), isFalse);
  });

  test('every kind of project', () async {
    final d = FakeDisk();
    const kinds = {
      'rs': ('Cargo.toml', 'target', 'cargo build'),
      'java': ('pom.xml', 'target', 'mvn install'),
      'ios': ('Podfile', 'Pods', 'pod install'),
      'droid': ('build.gradle.kts', 'build', './gradlew build'),
      'dart': ('pubspec.yaml', '.dart_tool', 'flutter pub get'),
      'infra': ('main.tf', '.terraform', 'terraform init'),
      'py': ('pyproject.toml', '.venv', 'create the environment again'),
    };
    kinds.forEach(
      (n, k) => d
        ..file('/h/code/$n/${k.$1}', 100)
        ..file('/h/code/$n/${k.$2}/x', 1 * gb),
    );
    d.file('/h/code/py/.venv/pyvenv.cfg', 100);
    final items = await recogniseOn(d);
    for (final MapEntry(key: n, value: k) in kinds.entries) {
      final i = items.singleWhere((i) => i.title == '$n: dependencies and build output');
      expect(i.paths, ['/h/code/$n/${k.$2}']);
      expect(i.restore.text, contains(k.$3));
    }
  });

  test('a Python environment on its own is no project: nothing says what was in it', () async {
    final items = await recogniseOn(
      FakeDisk()
        ..file('/h/code/envs/ml/pyvenv.cfg', 100)
        ..file('/h/code/envs/ml/lib/python3/site-packages/big/pyproject.toml', 100)
        ..file('/h/code/envs/ml/lib/python3/site-packages/big/x', 2 * gb),
    );
    expect(items.map((i) => i.ruleId), isNot(contains('project.build')));
    expect(
      items.map((i) => i.ruleId),
      isNot(contains('project.source')),
      reason: 'packages in it are not projects either',
    );
    expect(items.every((i) => i.candidate), isTrue);
  });

  test('in a project it is build output, also as .venv-something', () async {
    final items = await recogniseOn(
      FakeDisk()
        ..file('/h/code/lab/pyproject.toml', 100)
        ..file('/h/code/lab/.venv-ocr/pyvenv.cfg', 100)
        ..file('/h/code/lab/.venv-ocr/lib/python3/site-packages/big/x', 2 * gb)
        ..file('/h/code/lab/special/pyvenv.cfg', 100)
        ..file('/h/code/lab/special/x', 2 * gb),
    );
    expect(items.byRule('project.build').paths, ['/h/code/lab/.venv-ocr']);
  });

  test('a repository inside build output is checked before it goes', () async {
    FakeDisk disk() => repo()..file('$shop/node_modules/x', 1 * gb);
    expect((await recogniseOn(disk())).byRule('project.build').checkGit, isFalse);
    final d = disk()..file('$shop/node_modules/fork/.git/HEAD', 100);
    expect((await recogniseOn(d)).byRule('project.build').checkGit, isTrue);
  });

  test('git is asked about a file inside an environment, which often ignores itself', () async {
    final d = repo()
      ..file('$shop/venv/pyvenv.cfg', 100)
      ..file('$shop/venv/x', 1 * gb);
    final items = await recogniseOn(d, run: FakeGit(tracked: {'$shop/venv'}));
    expect(items.byRule('project.build').paths, ['$shop/venv']);
  });

  test('packages in a cache are not projects', () async {
    final items = await recogniseOn(
      FakeDisk()
        ..file('/h/go/pkg/mod/example.com/pdf@v1/go.mod', 100)
        ..file('/h/go/pkg/mod/example.com/pdf@v1/x', 1 * gb),
    );
    expect(items.map((i) => i.ruleId), ['go.modcache']);
    expect(items.single.actions.single.paths, ['/h/go/pkg/mod']);
  });

  test('idle comes from entries, .git/HEAD and .git/index', () async {
    Future<DateTime?> idle(FakeDisk d) async =>
        (await recogniseOn(d..file('$shop/node_modules/x', 1 * gb)))
            .byRule('project.build')
            .lastUsed;
    FakeDisk at(int days) => repo(days: days)
      ..dir('$shop/.git', modified: daysAgo(days))
      ..dir('$shop/node_modules', modified: daysAgo(days));
    expect(await idle(at(100)), daysAgo(100));
    expect(await idle(at(100)..file('$shop/.git/index', 100, modified: daysAgo(5))), daysAgo(5));
    expect(await idle(at(100)..file('$shop/README', 100, modified: daysAgo(7))), daysAgo(7));
    expect(await idle(at(100)..file('$shop/.DS_Store', 100, modified: daysAgo(1))), daysAgo(100));
    final tier = (await recogniseOn(at(100)..file('$shop/node_modules/x', 1 * gb)))
        .byRule('project.build')
        .tier;
    expect([tier.base, tier.when[Tier.t0]!.unusedDays], [Tier.t2, 90]);
  });

  test('a nested repository is a project of its own', () async {
    final items = await recogniseOn(
      repo()
        ..file('$shop/libs/ui/.git/HEAD', 100)
        ..file('$shop/libs/ui/package.json', 100)
        ..file('$shop/libs/ui/node_modules/x', 1 * gb),
    );
    expect(items.byRule('project.build').title, 'ui: dependencies and build output');
  });

  test('a repository in the home folder does not make everything a project', () async {
    final items = await recogniseOn(
      FakeDisk()
        ..file('/h/.git/HEAD', 100)
        ..file('/h/package.json', 100)
        ..file('/h/films/a', 1 * gb),
    );
    expect(items.hasRule('project.source'), isFalse);
  });

  test('tools under hidden folders and Library are not projects', () async {
    final items = await recogniseOn(
      FakeDisk()
        ..file('/h/.editor/extensions/a/package.json', 100)
        ..file('/h/.editor/extensions/a/node_modules/x', 1 * gb),
    );
    expect(items.hasRule('project.build'), isFalse);
  });
}
