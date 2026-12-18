import 'package:material_ui/material_ui.dart';
import 'package:videoplayer/features/tv/remote_tap.dart';

/// Look of the 4K player's controls and tool sheets: near-black surfaces,
/// soft cards and one purple accent.
class VxColors {
  VxColors._();

  static const Color bg = Color(0xFF0B0B0F);
  static const Color card = Color(0xFF16161C);
  static const Color cardHi = Color(0xFF1E1E26);
  static const Color border = Color(0x14FFFFFF);
  static const Color accent = Color(0xFF8B5CF6);
  static const Color text = Colors.white;
  static const Color muted = Color(0xFF9A9AA6);
  static const Color danger = Color(0xFFEF4444);
}

/// Bottom sheet with a handle, title row (optional [trailing] actions) and a
/// scrolling body.
Future<T?> showVxSheet<T>(
  BuildContext context, {
  required String title,
  String? subtitle,
  List<Widget> actions = const [],
  required WidgetBuilder builder,
  double maxHeightFactor = 0.88,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final h = MediaQuery.of(ctx).size.height;
      return SafeArea(
        top: false,
        child: Container(
          constraints: BoxConstraints(maxHeight: h * maxHeightFactor, maxWidth: 600),
          decoration: const BoxDecoration(
            color: VxColors.bg,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 8, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          color: VxColors.text,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          color: VxColors.muted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                    const Spacer(),
                    ...actions,
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, color: Colors.white70),
                    ),
                  ],
                ),
              ),
              const Divider(color: VxColors.border, height: 1),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                  child: builder(ctx),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class VxLabel extends StatelessWidget {
  const VxLabel(this.text, {super.key, this.badge});

  final String text;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Row(
        children: [
          Text(
            text,
            style: const TextStyle(
              fontFamily: 'Poppins',
              color: VxColors.text,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (badge != null) ...[
            const SizedBox(width: 8),
            VxBadge(badge!),
          ],
        ],
      ),
    );
  }
}

class VxBadge extends StatelessWidget {
  const VxBadge(this.text, {super.key, this.small = false});

  final String text;
  final bool small;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: small ? 5 : 7, vertical: small ? 1 : 2),
      decoration: BoxDecoration(
        color: VxColors.accent,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Poppins',
          color: Colors.white,
          fontSize: small ? 7.5 : 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

/// Rounded dark card.
class VxCard extends StatelessWidget {
  const VxCard({super.key, required this.child, this.padding = const EdgeInsets.all(14)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: VxColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: VxColors.border),
      ),
      child: child,
    );
  }
}

/// Segmented choice: one filled purple pill inside a dark track.
class VxSegmented<T> extends StatelessWidget {
  const VxSegmented({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onChanged,
    this.enabled,
  });

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  /// Values that can't be picked are dimmed (e.g. 1080p on a 720p video).
  final bool Function(T)? enabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: VxColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: VxColors.border),
      ),
      child: Row(
        children: [
          for (final v in values)
            Expanded(
              child: RemoteTap(
                onTap: (enabled?.call(v) ?? true) ? () => onChanged(v) : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: v == selected ? VxColors.accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    label(v),
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      color: (enabled?.call(v) ?? true) ? Colors.white : Colors.white24,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Card with a label and a purple switch.
class VxSwitchTile extends StatelessWidget {
  const VxSwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return VxCard(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    color: VxColors.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: const TextStyle(
                      fontFamily: 'Poppins',
                      color: VxColors.muted,
                      fontSize: 11.5,
                    ),
                  ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: VxColors.accent,
          ),
        ],
      ),
    );
  }
}

/// Full-width filled purple button.
class VxPrimaryButton extends StatelessWidget {
  const VxPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: VxColors.accent,
          disabledBackgroundColor: VxColors.accent.withValues(alpha: 0.35),
          foregroundColor: Colors.white,
          shape: const StadiumBorder(),
        ),
        icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 20),
        label: Text(
          label,
          style: const TextStyle(fontFamily: 'Poppins', fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

/// Full-width outlined button.
class VxOutlineButton extends StatelessWidget {
  const VxOutlineButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: Colors.white24),
          shape: const StadiumBorder(),
        ),
        icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 20),
        label: Text(
          label,
          style: const TextStyle(fontFamily: 'Poppins', fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

/// "02:05" or "1:02:05".
String vxTime(Duration d) {
  final h = d.inHours;
  final m = (d.inMinutes % 60).toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// Modal progress dialog for an export; [progress] is 0..100.
Future<void> showVxProgress(
  BuildContext context, {
  required String title,
  required Stream<double> progress,
  required VoidCallback onCancel,
  required String cancelLabel,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      backgroundColor: VxColors.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Text(
        title,
        style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
      ),
      content: StreamBuilder<double>(
        stream: progress,
        builder: (ctx, s) {
          final v = (s.data ?? 0).clamp(0, 100);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: s.hasData ? v / 100 : null,
                  minHeight: 8,
                  color: VxColors.accent,
                  backgroundColor: Colors.white12,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                s.hasData ? '${v.round()}%' : '…',
                style: const TextStyle(fontFamily: 'Poppins', color: Colors.white70),
              ),
            ],
          );
        },
      ),
      actions: [
        TextButton(
          onPressed: onCancel,
          child: Text(cancelLabel, style: const TextStyle(color: Colors.white70)),
        ),
      ],
    ),
  );
}
