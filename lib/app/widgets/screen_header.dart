import 'package:flutter/material.dart';

import '../theme.dart';

/// The title of a screen, a line under it, and what stands on the right.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader(this.title, {super.key, this.line, this.trailing});
  final String title;
  final String? line;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Row(
      spacing: 20,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Semantics(header: true, child: Text(title, style: titleStyle)),
              if (line != null) Text(line!, style: mutedStyle),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Scrolls when it must, and stands in the middle when there is room.
class CenteredScroll extends StatelessWidget {
  const CenteredScroll({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight, minWidth: box.maxWidth),
        child: Center(child: child),
      ),
    ),
  );
}
