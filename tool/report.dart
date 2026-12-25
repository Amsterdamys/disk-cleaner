// Prints what the app would say about this Mac. It removes nothing: it has no code for that.
//
//   dart run tool/report.dart [--free GB]
import 'dart:io';

import 'package:disk_cleaner/engine/analysis.dart';
import 'package:disk_cleaner/engine/disk/bulk_disk_reader.dart';
import 'package:disk_cleaner/engine/evidence/usage.dart';
import 'package:disk_cleaner/engine/format.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/kb/paths.dart';
import 'package:disk_cleaner/engine/plan/solver.dart';
import 'package:disk_cleaner/engine/platform/platform_services.dart';
import 'package:disk_cleaner/engine/platform/process_runner.dart';
import 'package:disk_cleaner/engine/store/store.dart';

Future<void> main(List<String> args) async {
  final at = args.indexOf('--free');
  final goal = at < 0 ? 0 : (double.parse(args[at + 1]) * 1e9).round();
  final run = SystemProcessRunner();
  final paths = await resolveUserPaths(run, Platform.environment);
  final df = (await run.run('df', ['-k', paths.home])).stdout.trim().split('\n').last;
  final sizes = RegExp(r'\s(\d+)\s+(\d+)\s+(\d+)\s').firstMatch(df)!;
  final free = int.parse(sizes[3]!) * 1024;

  final apps = {
    for (final m in RegExp(
      r'/([^/]+)\.app/Contents/MacOS/',
    ).allMatches((await run.run('ps', ['-axww', '-o', 'comm='])).stdout))
      m[1]!,
  }.map((name) => RunningApp('', name)).toList();

  final watch = Stopwatch()..start();
  final a = await analyseHere(
    AnalysisInput(
      reader: BulkDiskReader.new,
      runner: SystemProcessRunner.new,
      paths: paths,
      settings: const Settings(),
      volume: VolumeFacts(total: int.parse(sizes[1]!) * 1024, free: free),
      apps: apps,
      ruleTexts: {
        for (final f in Directory('assets/kb').listSync().whereType<File>())
          f.uri.pathSegments.last: f.readAsStringSync(),
      },
      appData: '${paths.home}/Library/Application Support/dev.diskcleaner.app',
      now: DateTime.now(),
    ),
    onProgress: (p) => stderr.write('\r${p.folders} folders'),
  );
  stderr.writeln('\r${watch.elapsed.inSeconds} s                ');

  String gb(int bytes) => formatBytes(bytes).padLeft(9);
  stdout.writeln(
    '${formatBytes(free)} free; not read: ${formatBytes(a.unreadBytes)} '
    '(${a.unreadable.length} closed folders)\n',
  );
  for (final c in a.categories.take(15)) {
    stdout.writeln('${gb(c.bytes)}  ${c.name}: ${c.line}');
  }
  for (final tier in Tier.values) {
    stdout.writeln('\n== ${tier.name}');
    for (final j in a.items.where((j) => j.verdict.tier == tier)) {
      stdout.writeln(
        '${gb(j.item.bytes)}  ${j.item.title}  [${j.verdict.reason}]  ${j.item.paths.first}',
      );
    }
  }
  final plan = makePlan(a.items, goal, BulkDiskReader(), DateTime.now());
  stdout.writeln(
    '\n== plan for ${formatBytes(goal)}: ${formatBytes(plan.selectedBytes)}, '
    'short by ${formatBytes(plan.shortBy)}',
  );
  for (final r in plan.selected) {
    stdout.writeln('${gb(r.action.bytes)}  ${r.action.method.name}  ${r.item.item.title}');
  }
}
