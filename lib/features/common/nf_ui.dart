import 'dart:collection';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

/// Colours of the new feature screens (Series, Smart Cleanup, Ringtone
/// cutter, Air Gesture): the app's dark violet look.
class NfColors {
  NfColors._();

  static const Color bg = Color(0xFF0E0B1A);
  static const Color card = Color(0xFF1B1530);
  static const Color cardHi = Color(0xFF241C40);
  static const Color border = Color(0xFF3A3160);
  static const Color accent = Color(0xFF4F14D0);
  static const Color accentSoft = Color(0xFF9C7BFF);
  static const Color text = Color(0xFFF4F1FF);
  static const Color muted = Color(0xFFB4ADD3);
  static const Color danger = Color(0xFFEF4444);

  static const Color greenBg = Color(0xFF1F4D3A);
  static const Color greenFg = Color(0xFF9BE7C0);
  static const Color amberBg = Color(0xFF4A3A12);
  static const Color amberFg = Color(0xFFFFD27A);
  static const Color violetBg = Color(0xFF2C2450);
  static const Color violetFg = Color(0xFFC9B6FF);
}

const String kNfFont = 'Poppins';

TextStyle nfText(double size, {FontWeight weight = FontWeight.w400, Color color = NfColors.text}) =>
    TextStyle(fontFamily: kNfFont, fontSize: size, fontWeight: weight, color: color);

/// Small rounded status tag ("Watched", "Half watched", "New").
class NfTag extends StatelessWidget {
  const NfTag(this.label, {super.key, required this.bg, required this.fg});
  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Text(label, style: nfText(11, weight: FontWeight.w600, color: fg)),
    );
  }
}

/// Full-width primary button of these screens.
class NfPrimaryButton extends StatelessWidget {
  const NfPrimaryButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.height = 52,
    this.color = NfColors.accent,
  });
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: enabled ? color : color.withValues(alpha: 0.4),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, color: Colors.white, size: 20),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: nfText(15, weight: FontWeight.w600, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Outlined secondary button.
class NfOutlineButton extends StatelessWidget {
  const NfOutlineButton({super.key, required this.label, required this.onTap, this.icon});
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: NfColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: NfColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, color: NfColors.text, size: 19),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: nfText(14, weight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dark app bar used by these screens.
PreferredSizeWidget nfAppBar(BuildContext context, String title, {List<Widget> actions = const []}) {
  return AppBar(
    backgroundColor: NfColors.bg,
    surfaceTintColor: Colors.transparent,
    foregroundColor: NfColors.text,
    elevation: 0,
    title: Text(title, style: nfText(18, weight: FontWeight.w700)),
    actions: actions,
  );
}

/// Video thumbnail from MediaStore, cached in memory for the session.
class NfAssetThumb extends StatefulWidget {
  const NfAssetThumb({
    super.key,
    required this.asset,
    this.width = 320,
    this.height = 180,
    this.fit = BoxFit.cover,
  });
  final AssetEntity asset;
  final int width;
  final int height;
  final BoxFit fit;

  static final LinkedHashMap<String, Uint8List> _cache = LinkedHashMap();
  static const int _max = 150;

  static Future<Uint8List?> load(AssetEntity a, int w, int h) async {
    final key = '${a.id}@${w}x$h';
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
      return hit;
    }
    try {
      final data = await a.thumbnailDataWithSize(ThumbnailSize(w, h), quality: 80);
      if (data != null) {
        _cache[key] = data;
        if (_cache.length > _max) _cache.remove(_cache.keys.first);
      }
      return data;
    } catch (_) {
      return null;
    }
  }

  @override
  State<NfAssetThumb> createState() => _NfAssetThumbState();
}

class _NfAssetThumbState extends State<NfAssetThumb> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(NfAssetThumb old) {
    super.didUpdateWidget(old);
    if (old.asset.id != widget.asset.id) _load();
  }

  Future<void> _load() async {
    final data = await NfAssetThumb.load(widget.asset, widget.width, widget.height);
    if (mounted) setState(() => _bytes = data);
  }

  @override
  Widget build(BuildContext context) {
    final b = _bytes;
    if (b == null) return const ColoredBox(color: NfColors.cardHi);
    return Image.memory(b, fit: widget.fit, gaplessPlayback: true);
  }
}

/// Thin progress line along the bottom of a thumbnail.
class NfProgressLine extends StatelessWidget {
  const NfProgressLine(this.value, {super.key});
  final double value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 4,
      child: Stack(
        children: [
          Container(color: Colors.white.withValues(alpha: 0.25)),
          FractionallySizedBox(
            widthFactor: value.clamp(0.0, 1.0),
            child: Container(color: NfColors.accentSoft),
          ),
        ],
      ),
    );
  }
}

String nfBytes(int bytes) {
  const gb = 1024 * 1024 * 1024;
  const mb = 1024 * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(0)} MB';
  return '${(bytes / 1024).toStringAsFixed(0)} KB';
}

String nfClock(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '${d.inMinutes}:$s';
}
