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
    return plain;
  }
}
