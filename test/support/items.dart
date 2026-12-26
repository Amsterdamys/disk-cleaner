import 'package:disk_cleaner/engine/evidence/open_files.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:disk_cleaner/engine/kb/rule.dart';
import 'package:disk_cleaner/engine/platform/process_runner.dart';
import 'package:disk_cleaner/engine/verdict/judge.dart';

import 'kb.dart';

/// An item with one action on /h/code/[name].
Item item(
  String name, {
  double size = 1,
  ItemClass cls = ItemClass.cache,
  TierRule tier = const TierRule(Tier.t0),
  Method? method,
  List<ItemAction>? actions,
  List<String>? paths,
  DateTime? lastUsed,
  RestoreInfo restore = const RestoreInfo('It comes back.'),
  HeldBy held = const HeldBy(),
  String? lockFile,
  String? ownerRunning,
  bool candidate = false,
  bool ownedByUser = true,
  bool checkGit = false,
  String category = 'Package manager caches',
  String? worktreeOf,
}) {
  final at = paths ?? ['/h/code/$name'];
  final bytes = (size * gb).round();
  return Item(
    id: 'test:$name',
    ruleId: 'test',
    title: name,
    category: category,
    ownerName: 'Example',
    what: 'What $name is.',
    consequence: 'Nothing breaks.',
    cls: cls,
    paths: at,
    bytes: bytes,
    actions:
        actions ??
        [
          ItemAction(
            id: 'a',
            label: 'Remove it',
            method: method ?? (cls.replaceable ? Method.delete : Method.trash),
            paths: at,
            bytes: bytes,
          ),
        ],
    restore: restore,
    tier: tier,
    lastUsed: lastUsed,
    held: held,
    lockFile: lockFile,
    ownerRunningName: ownerRunning,
    candidate: candidate,
    ownedByUser: ownedByUser,
    checkGit: checkGit,
    worktreeOf: worktreeOf,
  );
}

JudgedItem judged(Item i, Tier tier, [String reason = 'because']) =>
    JudgedItem(i, Verdict(tier, reason));

/// [lsof] in the form `p1\ncname\nn/path\n`.
Future<OpenFiles> openFiles({
  String lsof = 'p1\ncother\nn/x\n',
  String comm = '',
  String args = '',
}) => OpenFiles.snapshot(
  FakeProcessRunner()
    ..on('lsof', OpenFiles.lsofArgs, RunResult(stdout: lsof))
    ..on('ps', OpenFiles.commArgs, RunResult(stdout: comm))
    ..on('ps', OpenFiles.argsArgs, RunResult(stdout: args)),
);
