import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../engine/analysis.dart';
import '../engine/disk/bulk_disk_reader.dart';
import '../engine/platform/process_runner.dart';
import '../engine/scan/scanner.dart';
import '../engine/wire.dart';

/// Runs a scan in a process of its own: this app, started once more without a window. A scan
/// makes millions of objects, and cleaning up after them stops everything that shares their
/// memory. In the window's own process that froze it for a tenth of a second at a time.
class ScanProcess {
  const ScanProcess({this.executable, this.startLimit = const Duration(seconds: 30)});

  /// This app when null.
  final String? executable;

  /// How long it may take until it says that it runs.
  final Duration startLimit;

  static const _mark = '@scan ';

  Future<Analysis> run(
    ScanRequest request, {
    required void Function(ScanProgress) onProgress,
    required CancelToken cancel,
  }) async {
    final process = await Process.start(executable ?? Platform.resolvedExecutable, [
      '--scan-worker',
    ]);
    final done = Completer<String>();
    void fail(Object why) => done.isCompleted ? null : done.completeError(why);
    void stop(Object why) {
      fail(why);
      process.kill(ProcessSignal.sigkill);
    }

    final limit = Timer(startLimit, () => stop(StateError('it did not start')));
    final poll = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (cancel.cancelled) stop(ScanCancelled());
    });

    void read(String line) {
      if (!line.startsWith(_mark)) return; // the engine writes notes of its own
      limit.cancel();
      final text = line.substring(_mark.length + 1);
      switch (line[_mark.length]) {
        case 'p' when !done.isCompleted:
          final [folders as int, files as int, bytes as int, share as num, step as int] =
              jsonDecode(text) as List;
          onProgress(
            ScanProgress(
              folders,
              '',
              files: files,
              bytes: bytes,
              share: share.toDouble(),
              step: ScanStep.values[step],
            ),
          );
        case 'd' when !done.isCompleted:
          done.complete(text);
        case 'f':
          fail(StateError(jsonDecode(text) as String));
      }
    }

    const letters = Utf8Decoder(allowMalformed: true);
    final said = StringBuffer();
    final out = process.stdout.transform(letters).transform(const LineSplitter()).listen(read);
    final errors = process.stderr.transform(letters).listen(said.write);
    unawaited(
      process.exitCode.then((code) async {
        // What it said last may still be on its way.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final last = said.toString().trim().split('\n').last;
        fail(StateError('it ended early ($code) $last'));
      }),
    );
    unawaited(process.stdin.done.then((_) {}, onError: (_) {}));
    try {
      // The pipe stays open: when it closes, the scan knows that the window is gone.
      process.stdin.writeln(jsonEncode(request.toJson()));
      final result = await _decode(await done.future);
      if (cancel.cancelled) throw ScanCancelled();
      return result;
    } finally {
      poll.cancel();
      limit.cancel();
      process.kill(ProcessSignal.sigkill);
      unawaited(out.cancel());
      unawaited(errors.cancel());
    }
  }

  /// The same without a process.
  static Future<Analysis> here(
    ScanRequest request, {
    required void Function(ScanProgress) onProgress,
    required CancelToken cancel,
  }) => analyse(_input(request), onProgress: onProgress, cancel: cancel);

  static AnalysisInput _input(ScanRequest r) => AnalysisInput(
    reader: BulkDiskReader.new,
    runner: SystemProcessRunner.new,
    paths: r.paths,
    settings: r.settings,
    volume: r.volume,
    apps: r.apps,
    ruleTexts: r.ruleTexts,
    appData: r.appData,
    now: r.now,
    roots: r.roots,
    storeFolder: r.storeFolder,
    expectedFiles: r.expectedFiles,
  );

  static Future<Analysis> _decode(String text) => Isolate.run(() => decodeAnalysis(text));

  /// The whole program of the second process.
  static Future<Never> work() async {
    void say(String kind, Object? what) => stdout.writeln('$_mark$kind${jsonEncode(what)}');
    stdout.writeln('${_mark}h');
    final asked = Completer<String>();
    stdin
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) => asked.isCompleted ? null : asked.complete(line),
          onDone: () => exit(0),
          onError: (_) => exit(0),
        );
    try {
      final r = ScanRequest.fromJson(jsonDecode(await asked.future) as Map<String, Object?>);
      final text = await analyseInto(
        _input(r),
        _textAndSave(r.storeFolder),
        onProgress: (p) => say('p', [p.folders, p.files, p.bytes, p.share, p.step.index]),
      );
      stdout.writeln('${_mark}d$text');
    } on Object catch (e) {
      say('f', '$e');
    }
    await stdout.flush();
    exit(0);
  }
}

/// Runs in the isolate that made the result.
String Function(Analysis) _textAndSave(String? folder) => (a) {
  final text = encodeAnalysis(a);
  if (folder != null) SavedScan(folder).saveText(text);
  return text;
};
