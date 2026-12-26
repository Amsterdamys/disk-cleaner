import 'package:flutter/material.dart';

import '../../engine/items/item.dart';
import '../../engine/plan/shelf.dart';
import '../plain.dart';
import '../theme.dart';

/// The colour of a tier, always with its word: "● Safe", or with [size] "● 20.0 GB safe".
class TierMark extends StatelessWidget {
  const TierMark(this.tier, {super.key, this.size, this.note, this.style});
  final Tier tier;
  final String? size;

  /// Said after the word.
  final String? note;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final word = size == null ? tierWord(tier) : '$size ${tierWord(tier).toLowerCase()}';
    return _Mark(tierColor(tier), [word, ?note].join(' · '), style);
  }
}

/// The colour of a shelf, always with its name.
class ShelfMark extends StatelessWidget {
  const ShelfMark(this.shelf, {super.key, this.style});
  final Shelf shelf;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => _Mark(shelfColor(shelf), shelfWord(shelf), style);
}

class _Mark extends StatelessWidget {
  const _Mark(this.color, this.text, this.style);
  final Color color;
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final line = MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 15) * 1.4;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // In the middle of the first line.
        Container(
          width: 8,
          height: 8,
          margin: EdgeInsets.only(top: (line - 8) / 2, right: 7),
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        Flexible(child: Text(text, style: style)),
      ],
    );
  }
}
