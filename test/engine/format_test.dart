import 'package:disk_cleaner/engine/format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bytes', () {
    expect(formatBytes(24500000000), '24.5 GB');
    expect(formatBytes(999), '999 B');
    expect(formatBytes(1500000), '1.5 MB');
    expect(formatBytes(2000000000000), '2.0 TB');
    expect(formatBytes(0), '0 B');
  });

  test('a value that rounds up to 1000 moves to the next unit', () {
    expect(formatBytes(999960000), '1.0 GB');
  });

  test('ages', () {
    final now = DateTime(2026, 6, 30);
    expect(formatAge(DateTime(2026, 6, 28), now), '2 days ago');
    expect(formatAge(DateTime(2026, 6, 29), now), 'yesterday');
    expect(formatAge(DateTime(2026, 6, 30), now), 'today');
    expect(formatAge(DateTime(2026, 2, 1), now), '5 months ago');
    expect(formatAge(DateTime(2024, 6, 1), now), '2 years ago');
  });

  test('a time in the future is today', () {
    expect(formatAge(DateTime(2026, 7, 5), DateTime(2026, 6, 30)), 'today');
  });
}
