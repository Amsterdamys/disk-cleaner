import '../evidence/open_files.dart';
import '../guard/guard.dart';
import '../items/item.dart';
import '../kb/rule.dart';

class Verdict {
  const Verdict(this.tier, this.reason, {this.later = false});
  final Tier tier;

  /// Why, in a few plain words.
  final String reason;

  /// It cannot go now, but it can once nothing holds it or it has rested.
  final bool later;
}

class JudgedItem {
  const JudgedItem(this.item, this.verdict);
  final Item item;
  final Verdict verdict;
}

/// Whether it could go if nothing held it.
bool _offers(Item item) =>
    item.refusal == null &&
    item.actions.isNotEmpty &&
    (item.tier.base != Tier.notOffered || item.tier.when.isNotEmpty);

/// The decision table of design §13.3. The first line that matches ends it.
Verdict judge(Item item, Guard guard, OpenFiles open, DateTime now) {
  String? refusal;
  var allowed = item.actions.isEmpty;
  for (final a in item.actions) {
    for (final p in a.paths) {
      final d = guard.check(p, a.method);
      d.allowed ? allowed = true : refusal ??= d.reason;
    }
  }
  if (!allowed) return Verdict(Tier.notOffered, 'protected: ${refusal ?? 'nothing to remove'}');

  final touched = item.actions.isEmpty ? item.paths : {for (final a in item.actions) ...a.paths};
  for (final p in touched) {
    final holder = open.holderOf(p);
    if (holder != null) return Verdict(Tier.notOffered, 'in use by $holder', later: _offers(item));
  }
  final process = item.held.processName;
  if (item.lockFile != null ||
      (process != null && open.processMatches(process, item.held.argsContain)))
    return Verdict(Tier.notOffered, 'it is running', later: _offers(item));

  if (item.refusal case final why?) return Verdict(Tier.notOffered, why);
  if (item.actions.isEmpty) return const Verdict(Tier.notOffered, 'explained only');

  final v = _byRule(item, now);
  if (v.tier == Tier.t2 || v.tier == Tier.notOffered) return v;
  if (item.ownerRunningName != null) return Verdict(Tier.t2, 'quit ${item.ownerRunningName} first');
  if (!open.complete) return const Verdict(Tier.t2, 'could not check whether it is in use');
  // Whatever a rule says, only what comes back by itself is safe.
  return v.tier == Tier.t0 && !item.cls.replaceable ? Verdict(Tier.t1, v.reason) : v;
}

Verdict _byRule(Item item, DateTime now) {
  if (item.candidate)
    return Verdict(
      item.tier.base,
      item.category == 'Unrecognised' ? 'not recognised: look inside first' : 'only you can judge',
    );
  String? missed;
  for (final tier in const [Tier.t0, Tier.t1]) {
    final when = item.tier.when[tier];
    if (when == null) continue;
    final why = _missed(when, item, now);
    if (why == null) return Verdict(tier, _met(when, item, now));
    missed ??= why;
  }
  return Verdict(
    item.tier.base,
    missed ??
        item.tier.reason ??
        switch (item.tier.base) {
          Tier.t0 => 'it comes back by itself',
          Tier.t1 => 'likely not needed',
          _ => 'only you can judge',
        },
    later: item.tier.base == Tier.notOffered && missed != null,
  );
}

int _days(DateTime then, DateTime now) => now.difference(then).inDays;

String? _missed(TierWhen when, Item item, DateTime now) {
  if (when.ownedByUser && !item.ownedByUser) return 'it belongs to another user';
  final used = item.lastUsed;
  if (used == null) return 'it is not known when it was last used';
  if (when.unchangedHours case final h? when now.difference(used).inHours < h)
    return 'changed in the last $h hours';
  if (when.unusedDays case final d? when _days(used, now) < d) {
    final days = _days(used, now);
    return days < 1 ? 'last used today' : 'last used $days ${days == 1 ? 'day' : 'days'} ago';
  }
  return null;
}

String _met(TierWhen when, Item item, DateTime now) {
  final days = _days(item.lastUsed!, now);
  if (when.unusedDays != null) return 'not used for $days days';
  return days < 1
      ? 'it comes back by itself'
      : 'not changed for $days ${days == 1 ? 'day' : 'days'}';
}
