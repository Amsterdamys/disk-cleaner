import '../format.dart';

/// Why less space came free than expected, in one sentence. Null when it is close enough:
/// at least 90%, or within 1 GB.
String? explainGap({
  required int expected,
  required int measured,
  required int inTrash,
  required int snapshots,
  required int purgeableGrowth,
}) {
  final gap = expected - measured;
  if (gap <= 1000000000 || measured * 10 >= expected * 9) return null;
  // A reason has to be large enough to matter.
  if (inTrash * 4 >= gap)
    return '${formatBytes(inTrash)} is in the Trash and is freed when you empty it.';
  if (snapshots > 0)
    return '$snapshots local ${snapshots == 1 ? 'snapshot' : 'snapshots'} made before this run '
        'may still hold the space.';
  if (purgeableGrowth * 4 >= gap)
    return 'macOS counts ${formatBytes(purgeableGrowth)} as space it will free by itself.';
  return 'Some files shared their data with copies elsewhere, so removing them freed less.';
}
