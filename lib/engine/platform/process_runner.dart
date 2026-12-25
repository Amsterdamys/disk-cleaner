import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class RunResult {
  const RunResult({
    this.exitCode = 0,
    this.stdout = '',
    this.stderr = '',
    this.timedOut = false,
    this.missing = false,
  });

  final int exitCode;
  final String stdout, stderr;
  final bool timedOut, missing;

  bool get ok => exitCode == 0 && !timedOut && !missing;
}

/// Runs owner tools. An argument list, never a shell string; always a time limit;
/// every failure is a result.
abstract interface class ProcessRunner {
  Future<RunResult> run(
    String tool,
    List<String> args, {
    String? cwd,
    String? input,
    Duration limit = const Duration(seconds: 10),
  });
}

class SystemProcessRunner implements ProcessRunner {
  SystemProcessRunner({Map<String, String>? environment, List<String> extraDirs = const []}) {
    final env = environment ?? Platform.environment;
    final home = env['HOME'];
    // An app started from the Dock does not get the terminal's PATH.
    _dirs = {
      ...extraDirs,
      '/usr/bin', '/bin', '/usr/sbin', '/sbin', //
      '/opt/homebrew/bin', '/usr/local/bin',
      if (home != null) ...['$home/go/bin', '$home/.cargo/bin', '$home/.local/share/mise/shims'],
      ...?env['PATH']?.split(':').where((d) => d.startsWith('/')),
    }.toList();
    _environment = {
      ...env,
      'PATH': _dirs.join(':'),
      'LC_ALL': 'en_US.UTF-8',
      'GIT_OPTIONAL_LOCKS': '0', // a check must not change a repository
      'GIT_TERMINAL_PROMPT': '0',
    };
  }

  late final List<String> _dirs;
  late final Map<String, String> _environment;

  String? _find(String tool) {
    for (final d in _dirs) {
      final path = '$d/$tool';
      final s = FileStat.statSync(path);
      if (s.type == FileSystemEntityType.file && s.mode & 0x49 != 0) return path;
    }
    return null;
  }

  @override
  Future<RunResult> run(
    String tool,
    List<String> args, {
    String? cwd,
    String? input,
    Duration limit = const Duration(seconds: 10),
  }) async {
    final path = _find(tool);
    if (path == null) return const RunResult(exitCode: 127, missing: true);
    final Process process;
    try {
      process = await Process.start(
        path,
        args,
        workingDirectory: cwd,
        environment: _environment,
        includeParentEnvironment: false,
      );
    } on ProcessException catch (e) {
      return RunResult(exitCode: 126, stderr: e.message);
    }
    final out = BytesBuilder(copy: false), err = BytesBuilder(copy: false);
    final outDone = process.stdout.listen(out.add).asFuture<void>();
    final errDone = process.stderr.listen(err.add).asFuture<void>();
    // The tool may exit without reading its input.
    unawaited(process.stdin.done.then((_) {}, onError: (_) {}));
    if (input != null) process.stdin.write(input);
    unawaited(process.stdin.close().then((_) {}, onError: (_) {}));

    RunResult result({bool timedOut = false, int code = -1}) => RunResult(
      exitCode: code,
      stdout: utf8.decode(out.toBytes(), allowMalformed: true),
      stderr: utf8.decode(err.toBytes(), allowMalformed: true),
      timedOut: timedOut,
    );
    try {
      final done = await Future.wait([process.exitCode, outDone, errDone]).timeout(limit);
      return result(code: done.first as int);
    } on TimeoutException {
      // Not waiting for the pipes: a child of the tool may still hold them.
      process.kill(ProcessSignal.sigkill);
      return result(timedOut: true);
    }
  }
}

/// Answers what it was told; anything else is a missing tool.
class FakeProcessRunner implements ProcessRunner {
  final _answers = <String, RunResult>{};
  final calls = <String>[];

  static String _key(String tool, List<String> args) => [tool, ...args].join('\u0000');

  void on(String tool, List<String> args, RunResult result) => _answers[_key(tool, args)] = result;

  @override
  Future<RunResult> run(
    String tool,
    List<String> args, {
    String? cwd,
    String? input,
    Duration limit = const Duration(seconds: 10),
  }) async {
    calls.add([tool, ...args].join(' '));
    return _answers[_key(tool, args)] ?? const RunResult(exitCode: 127, missing: true);
  }
}
