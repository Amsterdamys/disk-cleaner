import 'package:yaml/yaml.dart';

import '../items/item.dart';
import 'path_pattern.dart';
import 'rule.dart';

const _tiers = {'T0': Tier.t0, 'T1': Tier.t1, 'T2': Tier.t2, 'none': Tier.notOffered};
const _methods = {
  'delete': Method.delete,
  'delete_contents': Method.deleteContents,
  'trash': Method.trash,
  'none': Method.none,
};

/// Throws [RuleError] on the first rule that is wrong: a rule that is half understood
/// must never decide what gets removed.
RuleSet loadRules(Map<String, String> yamlByFile, Map<String, String> variables) {
  final rules = <Rule>[];
  final ids = <String>{};
  final versions = <String>[];
  for (final file in yamlByFile.keys.toList()..sort()) {
    final doc = loadYaml(yamlByFile[file]!) as YamlMap;
    versions.add('$file:${doc['version']}');
    for (final r in doc['rules'] as YamlList) {
      final rule = _Reader(file, r as YamlMap, variables).read();
      if (!ids.add(rule.id)) throw RuleError(file, rule.id, 'this id is used twice');
      rules.add(rule);
    }
  }
  return RuleSet(versions.join(' '), rules);
}

class _Reader {
  _Reader(this.file, this.map, this.variables) : id = '${map['id']}';

  final String file, id;
  final YamlMap map;
  final Map<String, String> variables;

  Never _fail(String message) => throw RuleError(file, id, message);

  void _only(YamlMap m, Set<String> known) {
    for (final k in m.keys) {
      if (!known.contains(k)) _fail('unknown field "$k"');
    }
  }

  String _text(YamlMap m, String key) {
    final v = m[key];
    if (v is! String || v.trim().isEmpty) _fail('"$key" is missing');
    return v;
  }

  List<String> _list(Object? v) => switch (v) {
    null => const [],
    final String s => [s],
    final YamlList l => [for (final s in l) '$s'],
    _ => _fail('a list was expected, found $v'),
  };

  Rule read() {
    _only(map, const {
      'id', 'title', 'category', 'owner', 'match', 'group', 'class', 'what', 'consequence',
      'restore', 'in_use', 'check_git', 'actions', 'tier', //
    });
    _text(map, 'id');
    final cls = ItemClass.values.asNameMap()[_text(map, 'class')] ?? _fail('unknown class');
    final category = _text(map, 'category');
    if (!categories.contains(category)) _fail('unknown category "$category"');

    final owner = map['owner'] as YamlMap;
    _only(owner, const {'id', 'name'});
    final match = map['match'] as YamlMap;
    _only(match, const {'path', 'type', 'also', 'contains', 'min_bytes'});
    final restore = map['restore'] as YamlMap;
    _only(restore, const {'text', 'minutes', 'data_lost'});

    final List<PathPattern> patterns;
    try {
      patterns = [for (final p in _list(match['path'])) PathPattern(p, variables)];
    } on FormatException catch (e) {
      _fail(e.message);
    }
    if (patterns.isEmpty) _fail('"path" is missing');

    return Rule(
      id: id,
      title: _text(map, 'title'),
      category: category,
      ownerId: _text(owner, 'id'),
      ownerName: _text(owner, 'name'),
      what: _text(map, 'what'),
      consequence: _text(map, 'consequence'),
      cls: cls,
      patterns: patterns,
      also: [for (final a in _list(match['also'])) ?expandVariables(a, variables)],
      contains: match['contains'] as String?,
      minBytes: match['min_bytes'] as int? ?? 0,
      foldersOnly: switch (match['type']) {
        null || 'any' => false,
        'dir' => true,
        final t => _fail('unknown type "$t"'),
      },
      groupAll: switch (map['group']) {
        null || 'each' => false,
        'all' => true,
        final g => _fail('unknown group "$g"'),
      },
      checkGit: map['check_git'] as bool? ?? false,
      restore: RestoreInfo(
        _text(restore, 'text'),
        minutes: restore['minutes'] as int? ?? 0,
        dataLost: restore['data_lost'] as bool? ?? false,
      ),
      held: _held(),
      actions: _actions(cls),
      tier: _tier(cls),
    );
  }

  HeldBy _held() {
    final locks = <String>[];
    String? process, args;
    var ownerRunning = false;
    for (final c in map['in_use'] as YamlList? ?? const []) {
      c as YamlMap;
      _only(c, const {'lock_files', 'process', 'owner_running'});
      locks.addAll(_list(c['lock_files']));
      if (c['process'] case final YamlMap p) {
        _only(p, const {'name', 'args_contain'});
        process = _text(p, 'name');
        args = p['args_contain'] as String?;
      }
      ownerRunning |= c['owner_running'] as bool? ?? false;
    }
    return HeldBy(
      lockFiles: locks,
      processName: process,
      argsContain: args,
      ownerRunning: ownerRunning,
    );
  }

  List<ActionSpec> _actions(ItemClass cls) {
    final out = <ActionSpec>[];
    for (final a in map['actions'] as YamlList? ?? const []) {
      a as YamlMap;
      _only(a, const {'id', 'label', 'method', 'paths', 'keep'});
      final method = _methods[a['method']] ?? _fail('unknown method "${a['method']}"');
      if ((method == Method.delete || method == Method.deleteContents) && !cls.replaceable)
        _fail('delete is not allowed on class ${cls.name}');
      out.add(
        ActionSpec(
          id: _text(a, 'id'),
          label: _text(a, 'label'),
          method: method,
          paths: a['paths'] == null ? const ['.'] : _list(a['paths']),
          keep: _list(a['keep']),
        ),
      );
    }
    return out;
  }

  TierRule _tier(ItemClass cls) {
    final t = map['tier'] as YamlMap;
    _only(t, const {'default', 'T0_when', 'T1_when'});
    final base = _tiers[t['default']] ?? _fail('unknown tier "${t['default']}"');
    final when = <Tier, TierWhen>{};
    for (final MapEntry(key: name, value: tier) in {
      'T0_when': Tier.t0,
      'T1_when': Tier.t1,
    }.entries) {
      final w = t[name] as YamlMap?;
      if (w == null) continue;
      _only(w, const {'unused_days', 'unchanged_hours', 'owned_by_user'});
      when[tier] = TierWhen(
        unusedDays: w['unused_days'] as int?,
        unchangedHours: w['unchanged_hours'] as int?,
        ownedByUser: w['owned_by_user'] as bool? ?? false,
      );
    }
    if (!cls.replaceable && (base == Tier.t0 || when.containsKey(Tier.t0)))
      _fail('T0 is not allowed on class ${cls.name}');
    return TierRule(base, when);
  }
}
