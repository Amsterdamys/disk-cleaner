import 'dart:math';

import 'package:flutter/material.dart';

import '../theme.dart';

/// Parts of a whole as a ring, with the main figure in the middle. [parts] are fractions of
/// the whole; [label] says the same in words.
class Ring extends StatelessWidget {
  const Ring({
    super.key,
    required this.parts,
    required this.figure,
    required this.caption,
    required this.label,
    this.size = 250,
  });

  final List<(Color, double)> parts;
  final String figure, caption, label;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    excludeSemantics: true,
    child: Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: Color(0x668B6CFF), blurRadius: 44, offset: Offset(0, 6))],
      ),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 700),
        curve: Curves.easeOutQuart,
        builder: (context, t, child) => CustomPaint(painter: _RingPainter(parts, t), child: child),
        child: Center(
          child: SizedBox(
            width: size * .62,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    figure,
                    style: TextStyle(
                      fontSize: size * .17,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                    ),
                  ),
                  Text(caption, style: mutedStyle),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.parts, this.shown);
  final List<(Color, double)> parts;
  final double shown;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * .12;
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    canvas.drawCircle(center, radius, Paint()..color = const Color(0xFF221A52));
    final box = Rect.fromCircle(center: center, radius: radius - width / 2);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    canvas.drawArc(box, 0, 2 * pi, false, pen..color = const Color(0xFF43377C));
    var at = -pi / 2;
    for (final (color, share) in parts) {
      final sweep = 2 * pi * share.clamp(0, 1) * shown;
      if (sweep <= 0) continue;
      canvas.drawArc(box, at, sweep, false, pen..color = color);
      at += sweep;
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.parts != parts || old.shown != shown;
}
