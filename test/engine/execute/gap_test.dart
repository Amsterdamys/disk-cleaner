import 'package:disk_cleaner/engine/execute/gap.dart';
import 'package:flutter_test/flutter_test.dart';

const gb = 1000000000;

void main() {
  String? gap({
    int expected = 20 * gb,
    int measured = 5 * gb,
    int inTrash = 0,
    int snapshots = 0,
    int purgeable = 0,
  }) => explainGap(
    expected: expected,
    measured: measured,
    inTrash: inTrash,
    snapshots: snapshots,
    purgeableGrowth: purgeable,
  );

  test('silent when nearly all of it came', () {
    expect(gap(measured: 18 * gb), isNull);
    expect(gap(expected: 3 * gb, measured: 2 * gb), isNull);
    expect(gap(measured: 25 * gb), isNull);
  });

  test('the first reason that applies', () {
    expect(
      gap(inTrash: 14 * gb, snapshots: 2),
      '14.0 GB is in the Trash and is freed when you empty it.',
    );
    expect(
      gap(snapshots: 2, purgeable: 9 * gb),
      '2 local snapshots made before this run may still hold the space.',
    );
    expect(gap(snapshots: 1), '1 local snapshot made before this run may still hold the space.');
    expect(gap(purgeable: 9 * gb), 'macOS counts 9.0 GB as space it will free by itself.');
    expect(
      gap(),
      'Some files shared their data with copies elsewhere, so removing them freed less.',
    );
  });

  test('a little in the Trash does not explain a large gap', () {
    expect(gap(inTrash: 100000000, snapshots: 1), contains('snapshot'));
  });
}
