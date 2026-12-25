import '../scan/tree.dart';

/// Something a pattern found: a folder, or a file of at least 1 MB.
class PathMatch {
  PathMatch.folder(DirNode this.node, this.path, this.names) : file = null, folder = node;
  PathMatch.file(this.folder, BigFile this.file, this.path, this.names) : node = null;

  final String path;
  final Map<String, String> names;
  final DirNode? node;
  final BigFile? file;

  /// The folder itself, or the one that holds the file.
  final DirNode folder;

  int get bytes => node?.bytes ?? file!.bytes;
}

/// `~/.android/avd/{name}.avd`: `*` is any text in one segment, `{x}` captures it,
/// `{A,B}` is one of several names, `~` and `$NAME` come from the variables.
class PathPattern {
  PathPattern(this.source, Map<String, String> variables) {
    if (source.contains('**')) throw FormatException('** is not supported', source);
    final path = expandVariables(source, variables);
    if (path == null) return;
    final parts = path.split('/').skip(1).toList();
    final literal = parts.takeWhile((s) => !_special.hasMatch(s)).toList();
    _prefix = '/${literal.join('/')}';
    _rest = [for (final s in parts.skip(literal.length)) _Segment(s)];
    literalLength = path.replaceAll(RegExp(r'\*|\{[^}]*\}'), '').length;
  }

  static final _special = RegExp(r'[*{]');

  final String source;
  String? _prefix;
  late final List<_Segment> _rest;

  /// Characters that are not a wildcard: the longer, the more specific.
  int literalLength = 0;

  Iterable<PathMatch> matches(ScanResult scan) sync* {
    final prefix = _prefix;
    if (prefix == null) return;
    final start = scan.find(prefix);
    if (start != null) {
      yield* _descend(start, prefix, 0, const {});
    } else if (_rest.isEmpty) {
      final cut = prefix.lastIndexOf('/');
      final folder = cut > 0 ? scan.find(prefix.substring(0, cut)) : null;
      for (final f in folder?.bigFiles ?? const <BigFile>[]) {
        if (f.name == prefix.substring(cut + 1)) {
          yield PathMatch.file(folder!, f, prefix, const {});
        }
      }
    }
  }

  Iterable<PathMatch> _descend(DirNode at, String path, int i, Map<String, String> names) sync* {
    if (i == _rest.length) {
      yield PathMatch.folder(at, path, names);
      return;
    }
    for (final c in at.children) {
      final found = _rest[i].match(c.name);
      if (found != null) yield* _descend(c, '$path/${c.name}', i + 1, {...names, ...found});
    }
    if (i < _rest.length - 1) return;
    for (final f in at.bigFiles) {
      final found = _rest[i].match(f.name);
      if (found != null) yield PathMatch.file(at, f, '$path/${f.name}', {...names, ...found});
    }
  }
}

class _Segment {
  _Segment(String source) {
    final out = StringBuffer('^');
    var last = 0;
    for (final m in RegExp(r'\*|\{([^}]*)\}').allMatches(source)) {
      out.write(RegExp.escape(source.substring(last, m.start)));
      final inside = m.group(1);
      if (inside == null) {
        out.write('.*');
      } else if (inside.contains(',')) {
        out.write('(?:${inside.split(',').map((s) => RegExp.escape(s.trim())).join('|')})');
      } else {
        _names.add(inside);
        out.write('(.+)');
      }
      last = m.end;
    }
    out.write('${RegExp.escape(source.substring(last))}\$');
    _regExp = RegExp(out.toString(), dotAll: true);
  }

  final _names = <String>[];
  late final RegExp _regExp;

  Map<String, String>? match(String name) {
    final m = _regExp.firstMatch(name);
    if (m == null) return null;
    return {for (var i = 0; i < _names.length; i++) _names[i]: m.group(i + 1)!};
  }
}

/// Null when a variable has no value.
String? expandVariables(String path, Map<String, String> variables) {
  final m = RegExp(r'^(~|\$[A-Z_]+)').firstMatch(path);
  if (m == null) return path;
  final value = variables[m.group(1)];
  if (value == null || value.isEmpty) return null;
  return value + path.substring(m.end);
}

/// Whether [name] fits a pattern of one segment (`*` only).
bool nameMatches(String pattern, String name) => _Segment(pattern).match(name) != null;
