import 'package:flutter/material.dart';

import '../../engine/items/item.dart';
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
          decoration: BoxDecoration(shape: BoxShape.circle, color: tierColor(tier)),
        ),
        Flexible(child: Text([word, ?note].join(' · '), style: style)),
      ],
    );
  }
}
