import 'package:flutter/material.dart';

import '../../engine/scan/scanner.dart';
import '../app_model.dart';
import '../theme.dart';
import '../words.dart';
import 'buttons.dart';
import 'panel.dart';

/// "about 40 seconds left", or null while it is too early to say.
String? timeLeft(Duration spent, double share) {
  if (share < .04 || spent.inSeconds < 4) return null;
  if (share >= 1) return null;
  final left = spent.inMilliseconds * (1 - share) / share / 1000;
  if (left < 8) return 'a few seconds left';
  if (left < 85) return 'about ${(left / 10).ceil() * 10} seconds left';
  final minutes = (left / 60).round();
  return 'about ${left < 105 ? 'a minute and a half' : '$minutes minutes'} left';
}

/// How far a scan is. On every screen while one runs.
class ScanBar extends StatelessWidget {
  const ScanBar(this.model, {super.key});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final p = model.scanning!;
    final left = timeLeft(model.clock().difference(model.scanStarted), p.share);
    final percent = (p.share * 100).floor();
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Panel(
        radius: mediumRadius,
        padding: const EdgeInsets.fromLTRB(18, 12, 12, 14),
        child: Row(
          spacing: 18,
          children: [
            Expanded(
              child: Semantics(
                label: 'Scan',
                value: '$percent%',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 9,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            p.step == ScanStep.reading
                                ? 'Reading the disk'
                                : 'Checking what can go',
                            style: headingStyle,
                          ),
                        ),
                        Text('$percent%', style: headingStyle),
                      ],
                    ),
                    GlidingBar(p.share),
                    Text(
                      [
                        if (p.files > 0) '${count(p.files, 'file')} read',
                        left ?? 'working out how long it takes',
                      ].join(' · '),
                      style: smallStyle,
                    ),
                  ],
                ),
              ),
            ),
            QuietButton('Cancel', onPressed: model.cancelScan),
          ],
        ),
      ),
    );
  }
}

/// A bar that moves smoothly between the steps it is told, with a light that glides over it.
class GlidingBar extends StatefulWidget {
  const GlidingBar(this.value, {super.key});
  final double value;

  @override
  State<GlidingBar> createState() => _GlidingBarState();
}

class _GlidingBarState extends State<GlidingBar> with SingleTickerProviderStateMixin {
  late final _light = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _light.stop() : _light.repeat();
  }

  @override
  void dispose() {
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: widget.value),
      duration: const Duration(milliseconds: 500),
      builder: (context, value, _) =>
          CustomPaint(size: const Size.fromHeight(9), painter: _BarPainter(value, _light)),
    ),
  );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.value, this.light) : super(repaint: light);
  final double value;
  final Animation<double> light;

  @override
  void paint(Canvas canvas, Size size) {
    final round = Radius.circular(size.height / 2);
    final all = RRect.fromRectAndRadius(Offset.zero & size, round);
    canvas.drawRRect(all, Paint()..color = const Color(0xFF43377C));
    final width = (size.width * value).clamp(size.height, size.width);
    final done = Rect.fromLTWH(0, 0, width, size.height);
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(done, round))
      ..drawRect(
        done,
        Paint()..shader = const LinearGradient(colors: buttonColors).createShader(done),
      );
    if (light.isAnimating) {
      const beam = 140.0;
      final at = Rect.fromLTWH(-beam + (width + beam) * light.value, 0, beam, size.height);
      canvas.drawRect(
        at,
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0x00FFFFFF), Color(0x80FFFFFF), Color(0x00FFFFFF)],
          ).createShader(at),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.value != value;
}
