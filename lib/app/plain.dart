import '../engine/items/item.dart';
import '../engine/plan/solver.dart';
import '../engine/verdict/judge.dart';

/// What a group of things is called on screen, and what it is, for someone who does not know
/// the tools behind it.
class Plain {
  const Plain(this.name, this.what);
  final String name, what;
}

const _plain = {
  'Docker': Plain('Docker', 'Programs and databases that run in containers on this Mac.'),
  'Android emulators and SDK': Plain(
    'Simulated Android phones',
    'Virtual phones for testing Android apps, and the tools they need.',
  ),
  'iOS simulators': Plain('Simulated iPhones', 'Virtual iPhones and iPads for testing apps.'),
  'Project dependencies and build output': Plain(
    'Project files that can be made again',
    'Packages and build results inside your projects. Your own code is not in them.',
  ),
  'Git worktrees': Plain(
    'Extra copies of your projects',
    'Git worktrees: copies made for working on another branch.',
  ),
  'Package manager caches': Plain(
    'Downloaded packages',
    'Copies of code packages, kept so that the next install is faster.',
  ),
  'Language versions': Plain('Programming languages', 'Installed versions of Go, Node, Rust…'),
  'AI coding tools': Plain(
    'AI assistants',
    'Conversations and working files of tools such as Claude Code and Codex.',
  ),
  'Virtual machines': Plain('Virtual computers', 'Whole computers that run inside this Mac.'),
  'Local AI models': Plain('AI models', 'Models that were downloaded to run on this Mac.'),
  'IDE data': Plain('Code editors', 'Settings, history and caches of code editors.'),
  'Homebrew': Plain('Homebrew programs', 'Command-line programs installed with Homebrew.'),
  'Apps': Plain('Apps', 'The apps in your Applications folder.'),
  'App caches and logs': Plain(
    'Temporary files of apps',
    'Copies and notes that apps keep to run faster.',
  ),
  'App data': Plain('Data of apps', 'Settings, history and downloads that apps keep.'),
  'Leftovers of removed apps': Plain('Left by removed apps', 'Files of apps that are gone.'),
  'Downloads': Plain('Downloads', 'Large things in your Downloads folder.'),
  'Your files': Plain('Your own files', 'Large things in Documents, Pictures, Movies…'),
  'Trash': Plain('Trash', 'What you or an app moved to the Trash.'),
  'Temp and crash files': Plain(
    'Old temporary files',
    'Left behind by programs that have finished or crashed.',
  ),
  'macOS': Plain('macOS', 'Files of the system itself.'),
  'Projects': Plain('Your projects', 'Your own code and data.'),
  'Unrecognised': Plain('Not recognised', 'Large things this app does not know yet.'),
};

/// What is safe to remove of the AI tools is never a conversation.
const _aiWork = Plain('AI assistants', 'Working files of sessions that have ended.');

Plain plainOf(String category, [Tier? tier]) => category == 'AI coding tools' && tier == Tier.t0
    ? _aiWork
    : _plain[category] ?? Plain(category, '');

/// What happens when things of a category go, where one sentence is true for all of them.
String? afterwards(String category, Tier tier) => switch (category) {
  'Package manager caches' =>
    'Nothing breaks. The next install or build takes longer, because it gets them again.',
  'Temp and crash files' || 'App caches and logs' => 'Nothing breaks. Programs make new ones.',
  'AI coding tools' =>
    tier == Tier.t0 ? 'Nothing breaks.' : 'You can no longer continue or search what goes.',
  'Project dependencies and build output' =>
    'Your code stays. Before you work on a project again, its packages have to be installed and '
        'it has to be built again.',
  'Git worktrees' =>
    'Your projects and their branches stay. A copy with files that exist only in it goes to the '
        'Trash, so that you can bring it back.',
  'Android emulators and SDK' =>
    'The virtual phone is emptied: the apps and data in it go, the phone itself stays. '
        'Real phones are not touched.',
  _ => null,
};

/// What [j] would free; for a thing that stays, its size.
int bytesOf(JudgedItem j) =>
    j.verdict.tier == Tier.notOffered ? j.item.bytes : defaultAction(j.item)?.bytes ?? j.item.bytes;

/// What a tier means for the person.
String tierMeans(Tier tier) => switch (tier) {
  Tier.t0 => 'It comes back by itself when it is needed. Nothing of yours is in it.',
  Tier.t1 => 'Not used for a long time, and there is a way back.',
  Tier.t2 => 'It can go, but you may miss it. Look before you decide.',
  Tier.notOffered => 'In use now, your own work, or needed by macOS and your apps.',
};

/// Less than this does not help a full disk, so it does not stand in the way of what does.
const smallBytes = 500 * 1000 * 1000;

/// Whether a group of [bytes] steps back behind the biggest of its kind.
bool stepsBack(int bytes, int biggest) => bytes < smallBytes && biggest >= smallBytes;

/// The tiers as they are listed: the safest first, but a small one after the big ones. What
/// stays is last.
List<Tier> tierOrder(int Function(Tier) total) {
  const offered = [Tier.t0, Tier.t1, Tier.t2];
  bool small(Tier t) => total(t) < smallBytes;
  return [...offered.where((t) => !small(t)), ...offered.where(small), Tier.notOffered];
}
