import 'dart:convert';
import 'dart:io' show pid;
import 'dart:typed_data';

import '../guard/decompose.dart';
import '../kb/path_pattern.dart';
import '../platform/process_runner.dart';

/// Which programs run and what they have open, at one moment.
class OpenFiles {
  OpenFiles._(this.complete, this._holders, this._processes)
    : _paths = _holders.keys.toList()..sort();

  static const lsofArgs = ['-nP', '-F', 'pcn'];
  static const commArgs = ['-axww', '-o', 'pid=,comm='];
  static const argsArgs = ['-axww', '-o', 'pid=,args='];

  /// False when the list could not be made: then nothing may be called "not in use".
  final bool complete;

  /// Folded path → the program that has it open.
  final Map<String, String> _holders;
  final List<String> _paths;

  /// (program file name, full command line)
  final List<(String, String)> _processes;

  static Future<OpenFiles> snapshot(ProcessRunner run) async {
    const limit = Duration(seconds: 30);
    final (lsof, comm, args) = await (
      run.run('lsof', lsofArgs, limit: limit),
      run.run('ps', commArgs),
      run.run('ps', argsArgs),
    ).wait;

    final holders = <String, String>{};
    var program = '';
    var own = false;
    for (final line in const LineSplitter().convert(lsof.stdout)) {
      if (line.length < 2) continue;
      final value = line.substring(1);
      switch (line[0]) {
        case 'p':
          own = value == '$pid';
        case 'c':
          program = _decode(value);
        case 'n' when !own && value.startsWith('/'):
          final path = _decode(value);
          holders.putIfAbsent(foldName(path), () => program);
          // lsof prints a control character as ^A, which a name may also really contain.
          if (path.contains('^')) {
            final other = path.replaceAllMapped(
              RegExp(r'\^([@-_?])'),
              (m) => String.fromCharCode(m[1]!.codeUnitAt(0) ^ 0x40),
            );
            holders.putIfAbsent(foldName(other), () => program);
          }
      }
    }

    Map<String, String> byPid(RunResult r) => {
      for (final line in const LineSplitter().convert(r.stdout))
        if (RegExp(r'^\s*(\d+)\s+(.*)$').firstMatch(line) case final m?) m[1]!: m[2]!.trim(),
    };
    final commands = byPid(args);
    return OpenFiles._(
      // lsof ends with 1 whenever it could not see something, so its code says nothing.
      !lsof.missing && !lsof.timedOut && holders.isNotEmpty,
      holders,
      [
        for (final MapEntry(key: id, value: path) in byPid(comm).entries)
          (path.split('/').last, commands[id] ?? path),
      ],
    );
  }

  static String _decode(String s) {
    if (!s.contains(r'\')) return s;
    final out = BytesBuilder();
    final text = utf8.encode(s);
    for (var i = 0; i < text.length; i++) {
      if (text[i] != 0x5C || i + 1 == text.length) {
        out.addByte(text[i]);
        continue;
      }
      final next = String.fromCharCode(text[++i]);
      if (next == 'x' && i + 2 < text.length) {
        final code = int.tryParse(String.fromCharCodes(text, i + 1, i + 3), radix: 16);
        if (code != null) {
          out.addByte(code);
          i += 2;
          continue;
        }
      }
      final plain = const {'n': 10, 't': 9, 'r': 13, 'f': 12, 'b': 8, r'\': 0x5C}[next];
      if (plain == null) out.addByte(0x5C);
      out.addByte(plain ?? text[i]);
    }
    return utf8.decode(out.toBytes(), allowMalformed: true);
  }

  /// The program that has [path], or anything inside it, open.
  String? holderOf(String path) {
    final p = foldName(path);
    final exact = _holders[p];
    if (exact != null) return exact;
    final inside = '$p/';
    var low = 0, high = _paths.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      _paths[mid].compareTo(inside) < 0 ? low = mid + 1 : high = mid;
    }
    return low < _paths.length && _paths[low].startsWith(inside) ? _holders[_paths[low]] : null;
  }

  bool processMatches(String nameGlob, String? argsContain) => _processes.any(
    (p) => nameMatches(nameGlob, p.$1) && (argsContain == null || p.$2.contains(argsContain)),
  );
}
