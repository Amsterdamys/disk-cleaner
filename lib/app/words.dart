import '../engine/format.dart';

/// "2 minutes ago", "3 days ago".
String ago(DateTime then, DateTime now) {
  final d = now.difference(then);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} ${d.inMinutes == 1 ? 'minute' : 'minutes'} ago';
  if (d.inHours < 24) return '${d.inHours} ${d.inHours == 1 ? 'hour' : 'hours'} ago';
  return formatAge(then, now);
}

/// 123456 as "123,456".
String grouped(int n) => '$n'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');

/// "1 thing", "3 things".
String count(int n, String one, [String? many]) =>
    '${grouped(n)} ${n == 1 ? one : many ?? '${one}s'}';
