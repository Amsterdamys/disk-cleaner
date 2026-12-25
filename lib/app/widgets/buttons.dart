import 'package:flutter/material.dart';

import '../theme.dart';

/// The one main thing to do on a screen.
class MainButton extends StatelessWidget {
  const MainButton(this.label, {super.key, required this.onPressed, this.large = false});

  final String label;
  final VoidCallback? onPressed;
  final bool large;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: ButtonStyle(
      padding: WidgetStatePropertyAll(
        large
            ? const EdgeInsets.symmetric(horizontal: 36, vertical: 18)
            : const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      ),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      side: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.focused)
            ? const BorderSide(color: textColor, width: 2)
            : BorderSide.none,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled) ? mutedColor : textColor,
      ),
      overlayColor: const WidgetStatePropertyAll(Color(0x1FFFFFFF)),
      textStyle: WidgetStatePropertyAll(
        TextStyle(
          fontFamily: fontFamily,
          fontSize: large ? 18 : 15,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      backgroundBuilder: (context, states, child) => Ink(
        decoration: states.contains(WidgetState.disabled)
            ? const ShapeDecoration(shape: StadiumBorder(), color: panelColor)
            : const ShapeDecoration(
                shape: StadiumBorder(),
                gradient: LinearGradient(colors: buttonColors),
              ),
        child: child,
      ),
    ),
    child: Text(label, textAlign: TextAlign.center),
  );
}

/// Anything else to do.
class QuietButton extends StatelessWidget {
  const QuietButton(this.label, {super.key, required this.onPressed, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18, vertical: 14)),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      backgroundColor: const WidgetStatePropertyAll(panelColor),
      overlayColor: const WidgetStatePropertyAll(Color(0x1FFFFFFF)),
      foregroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled) ? mutedColor : textColor,
      ),
      side: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.focused)
            ? const BorderSide(color: accentTextColor, width: 2)
            : const BorderSide(color: lineColor),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontFamily: fontFamily, fontSize: 14, fontWeight: FontWeight.w600),
      ),
    );
    return icon == null
        ? TextButton(onPressed: onPressed, style: style, child: Text(label))
        : TextButton.icon(
            onPressed: onPressed,
            style: style,
            icon: Icon(icon, size: 17),
            label: Text(label),
          );
  }
}

/// One of a few choices, of which one holds.
class Choice extends StatelessWidget {
  const Choice(this.label, {super.key, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14, vertical: 8)),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      backgroundColor: WidgetStatePropertyAll(selected ? const Color(0xFF6B4BE0) : panelColor),
      foregroundColor: WidgetStatePropertyAll(selected ? textColor : mutedColor),
      overlayColor: const WidgetStatePropertyAll(Color(0x1FFFFFFF)),
      side: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.focused)
            ? const BorderSide(color: accentTextColor, width: 2)
            : BorderSide(color: selected ? Colors.transparent : lineColor),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontFamily: fontFamily, fontSize: 13, fontWeight: FontWeight.w600),
      ),
    ),
    child: Semantics(selected: selected, child: Text(label)),
  );
}
