import '../items/item.dart';
import 'path_pattern.dart';

/// Every condition that is set must hold.
class TierWhen {
  const TierWhen({this.unusedDays, this.unchangedHours, this.ownedByUser = false});
  final int? unusedDays, unchangedHours;
  final bool ownedByUser;
}

/// [base], unless the conditions of a better tier hold.
class TierRule {
  const TierRule(this.base, [this.when = const {}, this.reason]);
  final Tier base;
  final Map<Tier, TierWhen> when;

  /// Why [base], when that is known better than from [when].
  final String? reason;
}

class ActionSpec {
  const ActionSpec({
    required this.id,
    required this.label,
    required this.method,
    this.paths = const ['.'],
    this.keep = const [],
  });

  final String id, label;
  final Method method;

  /// Relative to the match; `.` is the match itself, a name may hold `*`.
  final List<String> paths;

  /// Names inside the match that always stay.
  final List<String> keep;
}

class RestoreInfo {
  const RestoreInfo(this.text, {this.minutes = 0, this.dataLost = false});
  final String text;
  final int minutes;
  final bool dataLost;
}

/// When something counts as in use, beyond an open file.
class HeldBy {
  const HeldBy({
    this.lockFiles = const [],
    this.processName,
    this.argsContain,
    this.ownerRunning = false,
  });

  final List<String> lockFiles;
  final String? processName, argsContain;
  final bool ownerRunning;
}

class Rule {
  const Rule({
    required this.id,
    required this.title,
    required this.category,
    required this.ownerId,
    required this.ownerName,
    required this.what,
    required this.consequence,
    required this.cls,
    required this.patterns,
    required this.restore,
    required this.actions,
    required this.tier,
    this.also = const [],
    this.foldersOnly = false,
    this.groupAll = false,
    this.checkGit = false,
    this.held = const HeldBy(),
    this.minBytes = 0,
    this.contains,
  });

  final String id, title, category, ownerId, ownerName, what, consequence;
  final ItemClass cls;
  final List<PathPattern> patterns;

  /// Sibling paths that belong to the same item, with `{names}` still in them.
  final List<String> also;

  /// A file that fits the path is not a match.
  final bool foldersOnly;

  /// All matches form one item.
  final bool groupAll;

  /// Never removed while a repository inside has unsaved work.
  final bool checkGit;
  final RestoreInfo restore;
  final HeldBy held;
  final List<ActionSpec> actions;
  final TierRule tier;
  final int minBytes;

  /// A file that must be directly inside the match.
  final String? contains;
}

class RuleError implements Exception {
  RuleError(this.file, this.ruleId, this.message);
  final String file, ruleId, message;
  @override
  String toString() => '$file, rule $ruleId: $message';
}

class RuleSet {
  const RuleSet(this.version, this.rules);
  final String version;
  final List<Rule> rules;
}

String fillNames(String template, Map<String, String> names) =>
    template.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) => names[m.group(1)] ?? m.group(0)!);
