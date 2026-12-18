
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../common/nf_ui.dart';

/// "Next episode in 5 s" card shown over the player when an episode ends.
/// Plays on its own when the count runs out; Cancel stays on the finished
/// episode.
class NextEpisodeCard extends StatefulWidget {
  const NextEpisodeCard({
    super.key,
    required this.asset,
    required this.code,
    required this.series,
    required this.title,
    required this.playNowLabel,
    required this.cancelLabel,
    required this.countdownLabel,
    required this.onPlay,
    required this.onCancel,
    this.seconds = 5,
  });

  final AssetEntity asset;
  final String code;
  final String series;

  /// "Next episode".
  final String title;
  final String playNowLabel;
  final String cancelLabel;

  /// "Starts in {s}s".
  final String countdownLabel;
  final VoidCallback onPlay;
  final VoidCallback onCancel;
  final int seconds;

  @override
  State<NextEpisodeCard> createState() => _NextEpisodeCardState();
}

class _NextEpisodeCardState extends State<NextEpisodeCard> with SingleTickerProviderStateMixin {
  late final AnimationController _count = AnimationController(
    vsync: this,
    duration: Duration(seconds: widget.seconds),
  );
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _count.addStatusListener((s) {
      if (s == AnimationStatus.completed) _play();
    });
    _count.forward();
  }

  void _play() {
    if (_done) return;
    _done = true;
    widget.onPlay();
  }

  void _cancel() {
    if (_done) return;
    _done = true;
    _count.stop();
    widget.onCancel();
  }

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 340,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: NfColors.bg.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: NfColors.border),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24)],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 112,
                    height: 63,
                    child: NfAssetThumb(asset: widget.asset, width: 224, height: 126),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.title, style: nfText(11.5, color: NfColors.accentSoft, weight: FontWeight.w600)),
                      Text(widget.code, style: nfText(16, weight: FontWeight.w700)),
                      Text(widget.series,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: nfText(12, color: NfColors.muted)),
                    ],
                  ),
                ),
                AnimatedBuilder(
                  animation: _count,
                  builder: (_, __) {
                    final left = (widget.seconds * (1 - _count.value)).ceil();
                    return SizedBox(
                      width: 40,
                      height: 40,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CircularProgressIndicator(
                            value: 1 - _count.value,
                            strokeWidth: 3,
                            color: NfColors.accentSoft,
                            backgroundColor: Colors.white12,
                          ),
                          Text('$left', style: nfText(14, weight: FontWeight.w700)),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),
            AnimatedBuilder(
              animation: _count,
              builder: (_, __) => Text(
                widget.countdownLabel
                    .replaceAll('{s}', '${(widget.seconds * (1 - _count.value)).ceil()}'),
                style: nfText(11.5, color: NfColors.muted),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: NfOutlineButton(label: widget.cancelLabel, onTap: _cancel)),
                const SizedBox(width: 10),
                Expanded(
                  child: NfPrimaryButton(
                    label: widget.playNowLabel,
                    icon: Icons.skip_next_rounded,
                    height: 48,
                    onTap: _play,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
