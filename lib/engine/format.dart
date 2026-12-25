/// Sizes and ages as text.
library;

/// Decimal units, as Finder does: `24.5 GB`.
String formatBytes(int bytes) {
  if (bytes < 1000) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1000;
  var unit = 0;
  while (double.parse(value.toStringAsFixed(1)) >= 1000 &&
      unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  return '${value.toStringAsFixed(1)} ${units[unit]}';
}

String formatAge(DateTime then, DateTime now) {
  // Whole calendar days; UTC avoids the 23- and 25-hour days of clock changes.
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(then.year, then.month, then.day)).inDays;
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 60) return '$days days ago';
  if (days < 730) return '${(days / 30).round()} months ago';
  return '${(days / 365).round()} years ago';
}
