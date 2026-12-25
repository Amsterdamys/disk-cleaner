import 'package:flutter/material.dart';

const _violet = [Color(0xFF8B6CFF), Color(0xFF6D4BE8)];
const _lilac = [Color(0xFFB79CFF), Color(0xFF8A63E8)];
const _pink = [Color(0xFFF472B6), Color(0xFFDB2777)];
const _orchid = [Color(0xFFE07BF2), Color(0xFFA32BC4)];
const _grey = [Color(0xFF8F86C2), Color(0xFF5E5594)];

enum TileColor {
  violet(_violet),
  lilac(_lilac),
  pink(_pink),
  orchid(_orchid),
  grey(_grey);

  const TileColor(this.colors);
  final List<Color> colors;
}

/// An icon on a small coloured tile. Violet, pink and grey only: other colours mean tiers.
class IconTile extends StatelessWidget {
  const IconTile(this.icon, this.color, {super.key, this.size = 44});

  factory IconTile.category(String category, {Key? key, double size = 44}) {
    final (icon, color) = switch (category) {
      'Docker' => (Icons.view_in_ar_outlined, TileColor.violet),
      'Android emulators and SDK' => (Icons.phone_android_outlined, TileColor.lilac),
      'iOS simulators' => (Icons.phone_iphone_outlined, TileColor.orchid),
      'Project dependencies and build output' => (Icons.widgets_outlined, TileColor.pink),
      'Package manager caches' => (Icons.inventory_2_outlined, TileColor.orchid),
      'Language versions' => (Icons.code_outlined, TileColor.lilac),
      'AI coding tools' => (Icons.auto_awesome_outlined, TileColor.grey),
      'Virtual machines' => (Icons.dns_outlined, TileColor.violet),
      'Local AI models' => (Icons.psychology_outlined, TileColor.pink),
      'IDE data' => (Icons.edit_note_outlined, TileColor.lilac),
      'Homebrew' => (Icons.local_drink_outlined, TileColor.orchid),
      'Apps' => (Icons.grid_view_outlined, TileColor.violet),
      'App caches and logs' => (Icons.layers_outlined, TileColor.lilac),
      'Leftovers of removed apps' => (Icons.layers_clear_outlined, TileColor.grey),
      'Downloads' => (Icons.download_outlined, TileColor.lilac),
      'Trash' => (Icons.delete_outline, TileColor.grey),
      'Temp and crash files' => (Icons.hourglass_empty_outlined, TileColor.pink),
      'macOS' => (Icons.laptop_mac_outlined, TileColor.grey),
      'Git worktrees' => (Icons.account_tree_outlined, TileColor.orchid),
      'App data' => (Icons.folder_special_outlined, TileColor.violet),
      'Your files' => (Icons.description_outlined, TileColor.pink),
      'Projects' => (Icons.folder_copy_outlined, TileColor.violet),
      _ => (Icons.question_mark_outlined, TileColor.grey),
    };
    return IconTile(icon, color, key: key, size: size);
  }

  final IconData icon;
  final TileColor color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: color.colors,
        ),
      ),
      child: Icon(icon, size: size * .52, color: Colors.white),
    ),
  );
}
