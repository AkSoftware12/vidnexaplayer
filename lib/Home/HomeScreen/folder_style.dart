import 'package:material_ui/material_ui.dart';

/// Icon and colour for a video folder, chosen from its name — so a folder's
/// icon says what it is (WhatsApp, Camera, Downloads…). A name nothing here
/// recognises gets the plain folder icon, never some other folder's.
///
/// Folder lists used to cycle a fixed list of icons by position, which gave
/// "Sad Videos" a Bluetooth icon and moved icons around whenever a folder
/// was added.
class FolderStyle {
  const FolderStyle(this.icon, this.color);

  final IconData icon;
  final Color color;

  static const FolderStyle plain =
      FolderStyle(Icons.folder_rounded, Color(0xFF2563EB));

  /// Checked in order, so the specific names come before the general ones
  /// ("whatsapp business" before "whatsapp", "screen record" before "record").
  static const List<(List<String>, FolderStyle)> _rules = [
    (['whatsapp'], FolderStyle(Icons.chat_rounded, Color(0xFF16A34A))),
    (['telegram'], FolderStyle(Icons.send_rounded, Color(0xFF0284C7))),
    (['instagram'], FolderStyle(Icons.camera_alt_rounded, Color(0xFFDB2777))),
    (['facebook', 'messenger'],
        FolderStyle(Icons.facebook_rounded, Color(0xFF1D4ED8))),
    (['snapchat'], FolderStyle(Icons.photo_camera_front_rounded, Color(0xFFCA8A04))),
    (['youtube', 'vidmate', 'snaptube'],
        FolderStyle(Icons.smart_display_rounded, Color(0xFFDC2626))),
    (['tiktok', 'moj', 'josh', 'reels', 'shorts'],
        FolderStyle(Icons.music_video_rounded, Color(0xFF111827))),
    (['bluetooth'], FolderStyle(Icons.bluetooth_rounded, Color(0xFF2563EB))),
    (['shareit', 'xender', 'nearby', 'quick share'],
        FolderStyle(Icons.swap_horiz_rounded, Color(0xFF0891B2))),
    (['screen record', 'screenrecord', 'screen_record', 'screencast', 'screen'],
        FolderStyle(Icons.screenshot_monitor_rounded, Color(0xFF0E7490))),
    (['camera', 'dcim'], FolderStyle(Icons.photo_camera_rounded, Color(0xFF475569))),
    (['download'], FolderStyle(Icons.download_rounded, Color(0xFF7C3AED))),
    (['movie', 'film'], FolderStyle(Icons.movie_rounded, Color(0xFFEA580C))),
    (['music', 'song', 'audio'], FolderStyle(Icons.music_note_rounded, Color(0xFFDB2777))),
    (['record', 'recorder'], FolderStyle(Icons.videocam_rounded, Color(0xFFDC2626))),
    (['sd card', 'sdcard'], FolderStyle(Icons.sd_card_rounded, Color(0xFFD97706))),
    (['recent', 'all video'], FolderStyle(Icons.video_library_rounded, Color(0xFF2563EB))),
  ];

  static FolderStyle of(String name) {
    final n = name.toLowerCase();
    for (final (keys, style) in _rules) {
      if (keys.any(n.contains)) return style;
    }
    // Plain folders still get a colour of their own, the same every time
    // for the same name, so a list of them isn't all blue.
    var h = 0;
    for (final c in n.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return FolderStyle(plain.icon, palette[h % palette.length]);
  }

  /// Colours a folder can be given, in the order the colour picker shows.
  static const List<Color> palette = [
    Color(0xFF2563EB), // blue
    Color(0xFF4F46E5), // indigo
    Color(0xFF7C3AED), // violet
    Color(0xFFC026D3), // fuchsia
    Color(0xFFDB2777), // pink
    Color(0xFFDC2626), // red
    Color(0xFFEA580C), // orange
    Color(0xFFD97706), // amber
    Color(0xFF65A30D), // lime
    Color(0xFF16A34A), // green
    Color(0xFF0D9488), // teal
    Color(0xFF0891B2), // cyan
    Color(0xFF475569), // slate
    Color(0xFF111827), // black
  ];

  /// The filled tile behind a folder icon: [color], a touch lighter at the
  /// top-left.
  static LinearGradient gradient(Color color) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color.lerp(color, Colors.white, 0.22)!, color],
      );

  /// A colourful folder card: tinted with [color]. Its shadow comes from
  /// [FolderShadow] around it — an Ink decoration's shadow is cut off at
  /// the card's edge.
  static BoxDecoration card(Color color, Color base, {double radius = 16}) =>
      BoxDecoration(
        color: Color.alphaBlend(color.withValues(alpha: 0.08), base),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      );
}

/// A soft shadow in [color] around a folder card; nothing when [enabled] is
/// false (the normal look).
class FolderShadow extends StatelessWidget {
  const FolderShadow({
    super.key,
    required this.color,
    required this.child,
    this.enabled = true,
    this.radius = 16,
  });

  final Color color;
  final Widget child;
  final bool enabled;
  final double radius;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.50),
            blurRadius: 16,
            spreadRadius: -1,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// A folder's icon, white on a tile filled with its colour.
class FolderIconTile extends StatelessWidget {
  const FolderIconTile({
    super.key,
    required this.style,
    this.size = 42,
    this.radius = 12,
    this.filled = true,
  });

  final FolderStyle style;
  final double size;
  final double radius;

  /// false gives the normal, light-tint tile.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    if (!filled) {
      // The normal look: the icon in its colour on a light tint.
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: style.color.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Icon(style.icon, size: size * 0.52, color: style.color),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: FolderStyle.gradient(style.color),
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: style.color.withValues(alpha: 0.28),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Icon(style.icon, size: size * 0.52, color: Colors.white),
    );
  }
}
