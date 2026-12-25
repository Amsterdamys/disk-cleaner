import 'package:flutter/material.dart';

import '../theme.dart';

/// A rounded translucent card.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
    this.radius = largeRadius,
  });

  final Widget child;
  final EdgeInsets padding;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: panelColor,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: lineColor),
    ),
    child: child,
  );
}

/// Something to press that is no button: a card, a row, a sidebar entry. Shows hover, and a
/// ring when it has the keyboard focus.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onTap,
    required this.child,
    this.radius = mediumRadius,
    this.color = Colors.transparent,
    this.border = Colors.transparent,
    this.selected = false,
    this.focusNode,
    this.onFocus,
  });

  final VoidCallback? onTap;
  final Widget child;
  final double radius;
  final Color color, border;
  final bool selected;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocus;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hover = false, _focus = false;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(widget.radius);
    return Semantics(
      button: true,
      selected: widget.selected,
      child: InkWell(
        onTap: widget.onTap,
        mouseCursor: widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
        focusNode: widget.focusNode,
        borderRadius: radius,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        highlightColor: const Color(0x14FFFFFF),
        onHover: (on) => setState(() => _hover = on),
        onFocusChange: (on) {
          setState(() => _focus = on);
          widget.onFocus?.call(on);
        },
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 120),
          foregroundDecoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: _focus ? accentTextColor : widget.border,
              width: _focus ? 2 : 1,
            ),
          ),
          decoration: BoxDecoration(
            color: _hover && widget.onTap != null
                ? Color.alphaBlend(const Color(0x0FFFFFFF), widget.color)
                : widget.color,
            borderRadius: radius,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
