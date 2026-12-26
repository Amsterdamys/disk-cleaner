import 'package:flutter/material.dart';

import '../../engine/format.dart';
import '../theme.dart';
import 'panel.dart';

/// One line for everything too small to matter; it opens and closes.
class SmallerRow extends StatelessWidget {
  const SmallerRow({
    super.key,
    required this.things,
    required this.bytes,
    required this.open,
    required this.onTap,
  });

  final int things, bytes;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    radius: smallRadius,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Text('$things smaller ${things == 1 ? 'thing' : 'things'}', style: smallStyle),
          ),
          Text(formatBytes(bytes), style: smallStyle),
          Icon(open ? Icons.expand_more : Icons.chevron_right, size: 20, color: mutedColor),
        ],
      ),
    ),
  );
}
