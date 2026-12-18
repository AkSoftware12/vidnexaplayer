import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../DarkMode/dark_mode.dart';
import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../Utils/app_palette.dart';
import 'app_theme.dart';
import 'app_theme_controller.dart';
import 'theme_strings.dart';
import 'themes_entry.dart';
import 'themes_new_badge.dart';

/// "इस theme का अपना रंग है" under the dimmed accent colours.
String ownColourNote(String lang) => ThemeStrings.t(lang, 'tm_own_colour');

/// Profile → Look & feel → "Themes" line: current theme's name and ›.
class ThemesLookRow extends StatelessWidget {
  const ThemesLookRow({super.key});

  @override
  Widget build(BuildContext context) {
    AppPalette.sync(context);
    final theme = context.watch<ThemeProvider>();
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    final name = AppThemeController.instance.chosenSpecial?.name ??
        AppThemes.classic(dark: theme.isDark).name;

    return Material(
      color: AppPalette.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => openThemesPage(context),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 12.sp, vertical: 10.sp),
          child: Row(
            children: [
              ThemesRowIcon(size: 38.sp, radius: 12),
              SizedBox(width: 12.sp),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            ThemeStrings.t(lang, 'tm_title'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w600,
                              color: AppPalette.textH,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const ThemesNewBadge(),
                      ],
                    ),
                    Text(
                      ThemeStrings.t(lang, 'tm_row_sub_profile'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 11.sp,
                        color: AppPalette.textB,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 8.sp),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 110.sp),
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: theme.accentColor,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: AppPalette.icon),
            ],
          ),
        ),
      ),
    );
  }
}
