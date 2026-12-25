import 'package:flutter/material.dart';

import '../../engine/items/item.dart';
import '../theme.dart';

class TierDot extends StatelessWidget {
  const TierDot(this.tier, {super.key});
  final Tier tier;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    margin: const EdgeInsets.only(right: 7),
    decoration: BoxDecoration(shape: BoxShape.circle, color: tierColor(tier)),
  );
}

/// The colour of a tier, always with its word: "● Safe", or with [size] "● 20.0 GB safe".
class TierMark extends StatelessWidget {
  const TierMark(this.tier, {super.key, this.size, this.style});
  final Tier tier;
  final String? size;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      TierDot(tier),
      Flexible(
        child: Text(
          size == null ? tierWord(tier) : '$size ${tierWord(tier).toLowerCase()}',
          style: style,
        ),
      ),
    ],
  );
}
