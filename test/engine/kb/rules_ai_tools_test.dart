import 'package:disk_cleaner/engine/disk/fake_disk.dart';
import 'package:disk_cleaner/engine/items/item.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/kb.dart';

void main() {
  test('Claude Code scratch and sessions', () async {
    final m = await matchAll(
      FakeDisk()
        ..file('/private/tmp/claude-501/s/123/x', 5 * mb)
        ..file('/private/tmp/claude-501/-h-code-app/0a1b/x', 5 * mb)
        ..file('/h/.claude/projects/-h-code-app/0a1b.jsonl', 5 * mb)
        ..file('/h/.claude-work/projects/-h-code-app/0a1b.jsonl', 5 * mb)
        ..file('/h/.claude/plugins/x', 5 * mb),
    );
    expect(
      m['ai.claude.scratch'],
      unorderedEquals([
        '/private/tmp/claude-501/s/123',
        '/private/tmp/claude-501/-h-code-app/0a1b',
      ]),
    );
    expect(
      m['ai.claude.sessions'],
      unorderedEquals(['/h/.claude/projects/-h-code-app', '/h/.claude-work/projects/-h-code-app']),
    );

    final scratch = rule('ai.claude.scratch');
    expect(scratch.checkGit, isTrue);
    expect(scratch.tier.base, Tier.notOffered);
    expect(scratch.tier.when[Tier.t0]!.unchangedHours, 24);

    final sessions = rule('ai.claude.sessions').actions.single;
    expect(sessions.method, Method.trash);
    expect(sessions.keep, ['memory'], reason: 'saved notes are not transcripts');
    expect(sessions.paths, ['*']);
  });

  test('Codex: sessions by month can go, its other files cannot', () async {
    final m = await matchAll(
      FakeDisk()
        ..file('/h/.codex/sessions/2026/09/x.jsonl', 5 * mb)
        ..file('/h/.codex/logs_2.sqlite', 5 * mb)
        ..file('/h/.codex/auth.json', 5 * mb)
        ..file('/h/.codex/config.toml', 5 * mb)
        ..file('/h/.codex/memories/x', 5 * mb),
    );
    expect(m, {
      'ai.codex.sessions': ['/h/.codex/sessions/2026/09'],
      'ai.codex.history': ['/h/.codex/logs_2.sqlite'],
    });
    expect(rule('ai.codex.sessions').tier.when[Tier.t1]!.unusedDays, 90);
    expect(rule('ai.codex.history').actions, isEmpty);
    expect(rule('ai.codex.history').tier.base, Tier.notOffered);
  });

  test('Cursor: caches only', () async {
    const app = '/h/Library/Application Support/Cursor';
    final m = await matchAll(
      FakeDisk()
        ..file('$app/CachedData/x', 5 * mb)
        ..file('$app/Code Cache/x', 5 * mb)
        ..file('$app/User/x', 5 * mb),
    );
    expect(m['ai.cursor.cache'], unorderedEquals(['$app/CachedData', '$app/Code Cache']));
    expect(m, hasLength(1));
    expect(rule('ai.cursor.cache').held.ownerRunning, isTrue);
  });
}
