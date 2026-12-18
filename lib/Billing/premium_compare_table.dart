import 'package:material_ui/material_ui.dart';

import '../LocalMusic/MusicUi/player_themes.dart' show PlayerThemes;
import 'premium_table_strings.dart';

/// Colours for [PremiumCompareTable], handed in by the screen that shows it,
/// so the table always follows that screen's palette (and whatever re-colours
/// it) instead of carrying colours of its own.
class PremiumTableColors {
  const PremiumTableColors({
    required this.panel,
    required this.border,
    required this.heading,
    required this.text,
    required this.muted,
    required this.accent,
  });

  final Color panel;
  final Color border;
  final Color heading;
  final Color text;
  final Color muted;

  /// Premium cells that are better than Free.
  final Color accent;
}

/// Free vs Premium, one row per benefit, stating what the app does today.
///
/// The music themes row counts the player's real themes, so it stays right as
/// themes are added. A Premium cell is highlighted only when it differs from
/// Free — rows where both are the same are not dressed up as a perk.
class PremiumCompareTable extends StatelessWidget {
  const PremiumCompareTable({
    super.key,
    required this.lang,
    required this.colors,
  });

  final String lang;
  final PremiumTableColors colors;

  @override
  Widget build(BuildContext context) {
    String t(String k) => PremiumTableStrings.t(lang, k);

    final int musicAll = PlayerThemes.all.length;
    final int musicFree = PlayerThemes.all.where((m) => m.free).length;

    final List<(String, String, String)> rows = [
      (t('pt_ads'), t('pt_ads_free'), t('pt_ads_premium')),
      (t('pt_app_themes'), t('pt_app_themes_free'), t('pt_app_themes_premium')),
      (
        t('pt_music_themes'),
        t('pt_music_free')
            .replaceAll('{free}', '$musicFree')
            .replaceAll('{ad}', '${musicAll - musicFree}'),
        t('pt_music_premium').replaceAll('{all}', '$musicAll'),
      ),
      (t('pt_enhance'), t('pt_with_ad'), t('pt_always')),
      (t('pt_vault'), t('pt_unlimited'), t('pt_unlimited')),
      (t('pt_compressor'), t('pt_unlimited'), t('pt_unlimited')),
      (t('pt_recap'), t('pt_recap_count'), t('pt_recap_count')),
      (t('pt_wallpaper'), t('pt_one_video'), t('pt_one_video')),
      (t('pt_tv_themes'), t('pt_no'), t('pt_yes')),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            t('pt_title'),
            style: _style(15, FontWeight.w800, colors.heading),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          decoration: BoxDecoration(
            color: colors.panel,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            children: [
              _row(t('pt_col_feature'), t('pt_col_free'), t('pt_col_premium'),
                  header: true),
              for (final r in rows) ...[
                Container(height: 1, color: colors.border),
                _row(r.$1, r.$2, r.$3),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(String label, String free, String premium, {bool header = false}) {
    final bool better = !header && premium != free;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            flex: 11,
            child: Text(
              label,
              style: header
                  ? _style(11, FontWeight.w700, colors.muted)
                  : _style(12, FontWeight.w600, colors.heading),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 9,
            child: Text(
              free,
              textAlign: TextAlign.center,
              style: header
                  ? _style(11, FontWeight.w700, colors.muted)
                  : _style(11, FontWeight.w500, colors.text),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 9,
            child: Text(
              premium,
              textAlign: TextAlign.center,
              style: _style(
                11,
                FontWeight.w700,
                header || better ? colors.accent : colors.text,
              ),
            ),
          ),
        ],
      ),
    );
  }

  TextStyle _style(double size, FontWeight weight, Color color) => TextStyle(
        fontFamily: 'Outfit',
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: 1.25,
      );
}
