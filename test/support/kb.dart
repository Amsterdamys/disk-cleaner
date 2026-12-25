import 'dart:io';

import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/kb/rule.dart';
import 'package:disk_cleaner/engine/kb/rule_loader.dart';
import 'package:disk_cleaner/engine/scan/scanner.dart';
import 'package:disk_cleaner/engine/scan/tree.dart';

const mb = 1000000;
const gb = 1000000000;

const testVariables = {
  '~': '/h',
  r'$TMP': '/private/var/folders/xx/yy/T',
  r'$CACHE': '/private/var/folders/xx/yy/C',
  r'$GOMODCACHE': '/h/go/pkg/mod',
  r'$GOCACHE': '/h/Library/Caches/go-build',
  r'$PNPM_STORE': '/h/Library/pnpm/store',
};

Future<ScanResult> scanFake(FakeDisk d) => Scanner(() => d, isolates: 0).scan(scanRoots('/h'));

/// The app's own rule files.
Map<String, String> ruleTexts() => {
  for (final f in Directory('assets/kb').listSync().whereType<File>())
    if (f.path.endsWith('.yaml')) f.uri.pathSegments.last: f.readAsStringSync(),
};

RuleSet realRules([Map<String, String> variables = testVariables]) =>
    loadRules(ruleTexts(), variables);

Rule rule(String id) => realRules().rules.singleWhere((r) => r.id == id);

/// Rule id → the paths it matches on [d].
Future<Map<String, List<String>>> matchAll(FakeDisk d) async {
  final scan = await scanFake(d);
  final out = <String, List<String>>{};
  for (final r in realRules().rules) {
    final paths = {
      for (final p in r.patterns)
        for (final m in p.matches(scan))
          if (r.contains == null || d.stat('${m.path}/${r.contains}') != null) m.path,
    }.toList();
    if (paths.isNotEmpty) out[r.id] = paths;
  }
  return out;
}
