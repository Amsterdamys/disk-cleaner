import 'package:flutter/material.dart';

import '../../engine/execute/executor.dart';
import '../../engine/format.dart';
import '../app_model.dart';
import '../theme.dart';
import '../widgets/buttons.dart';
import '../widgets/panel.dart';
import '../widgets/screen_header.dart';

/// What is being removed right now.
class RunScreen extends StatelessWidget {
  const RunScreen(this.running, {super.key});
  final RunProgress running;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ScreenHeader(
        running.dryRun ? 'Checking the plan' : 'Removing',
        line: running.dryRun
            ? 'Nothing is removed.'
            : 'Each thing is checked again right before it goes. Keep the app open.',
      ),
      Expanded(
        child: CenteredScroll(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                Text(
                  running.title.isEmpty ? 'Getting ready' : running.title,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  textAlign: TextAlign.center,
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    minHeight: 9,
                    value: running.total == 0 ? 0 : running.done / running.total,
                    backgroundColor: const Color(0xFF43377C),
                    color: accentColor,
                  ),
                ),
                Text('${running.done + 1} of ${running.total}', style: mutedStyle),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

/// What a run, or a dry run, came to.
class ReportScreen extends StatelessWidget {
  const ReportScreen(this.model, this.report, {super.key});
  final AppModel model;
  final RunReport report;

  @override
  Widget build(BuildContext context) {
    final would = report.rows.where((r) => r.done).fold(0, (s, r) => s + r.expected);
    final freed = report.freeAfter - report.freeBefore;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScreenHeader(
          report.dryRun
              ? 'Dry run: would free ${formatBytes(would)}'
              : '${formatBytes(freed < 0 ? 0 : freed)} freed',
          line: report.dryRun
              ? 'Nothing was removed.'
              : '${formatBytes(report.freeBefore)} free before, '
                    '${formatBytes(report.freeAfter)} now',
          trailing: report.dryRun
              ? MainButton('Back to the plan', onPressed: model.closeReport)
              : MainButton(
                  'Done',
                  onPressed: () {
                    model.closeReport();
                    model.go(Screen.overview);
                  },
                ),
        ),
        for (final note in [?report.gap, ?report.historyProblem])
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Panel(
              radius: mediumRadius,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                spacing: 12,
                children: [
                  const Icon(Icons.info_outline, size: 20, color: mutedColor),
                  Expanded(child: Text(note)),
                ],
              ),
            ),
          ),
        Expanded(
          child: ListView.builder(
            itemCount: report.rows.length,
            itemBuilder: (context, i) => _row(report.rows[i]),
          ),
        ),
      ],
    );
  }

  Widget _row(RowResult r) {
    final (icon, color, note) = switch (r) {
      RowResult(:final skipped?) => (
        Icons.remove_circle_outline,
        mutedColor,
        'Left alone: $skipped',
      ),
      RowResult(:final error?) => (Icons.error_outline, failColor, error),
      _ => (
        Icons.check_circle_outline,
        accentTextColor,
        switch ((report.dryRun, r.row.undoable && !report.emptied)) {
          (true, true) => 'Would go to the Trash',
          (true, false) => 'Would be deleted',
          (false, true) =>
            report.historyProblem == null
                ? 'In the Trash. You can restore it from History.'
                : 'In the Trash.',
          (false, false) => 'Deleted',
        },
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Panel(
        radius: 12,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          spacing: 12,
          children: [
            Icon(icon, size: 20, color: color),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.row.item.item.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(note, style: smallStyle.copyWith(color: r.error == null ? null : failColor)),
                ],
              ),
            ),
            Text(
              formatBytes(r.done ? r.expected : r.freed),
              style: TextStyle(fontWeight: FontWeight.w700, color: r.done ? textColor : mutedColor),
            ),
          ],
        ),
      ),
    );
  }
}
