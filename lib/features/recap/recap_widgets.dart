import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import 'recap_log.dart';
import 'recap_page.dart';
import 'recap_service.dart';
import 'recap_stats.dart';
import 'recap_strings.dart';

const _purple = Color(0xFF4F14D0);
const _purpleDeep = Color(0xFF240A63);

/// "November's Recap is ready" on Home, days 1–7 of the month, when last
/// month had an hour or more. "Later" hides it for that month.
class RecapHomeCard extends StatefulWidget {
  const RecapHomeCard({super.key});

  @override
  State<RecapHomeCard> createState() => _RecapHomeCardState();
}

class _RecapHomeCardState extends State<RecapHomeCard> {
  MonthlyRecap? _recap;

  @override
  void initState() {
    super.initState();
    RecapService.homeCard().then((r) {
      if (mounted) setState(() => _recap = r);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final r = _recap;
    if (r == null) return const SizedBox.shrink();
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => RecapStrings.t(lang, k);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 10),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [_purple, _purpleDeep]),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.auto_awesome_rounded, color: Color(0xFFFBBF24)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    t('rc_card_title').replaceAll('{month}', RecapStrings.monthName(lang, r.month)),
                    style: const TextStyle(
                        fontFamily: 'Poppins', color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 34, top: 2),
              child: Text(
                t('rc_card_sub').replaceAll('{h}', r.hours.round().toString()),
                style: const TextStyle(fontFamily: 'Poppins', color: Colors.white70, fontSize: 12.5),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () {
                    RecapService.dismiss(r.year, r.month);
                    setState(() => _recap = null);
                  },
                  child: Text(t('rc_later'), style: const TextStyle(color: Colors.white70)),
                ),
                const SizedBox(width: 6),
                FilledButton(
                  onPressed: () => openRecap(context, r),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: _purple,
                    shape: const StadiumBorder(),
                  ),
                  child: Text(t('rc_view'), style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Settings → "My Recap": the last 12 months with something in them.
class RecapListPage extends StatefulWidget {
  const RecapListPage({super.key});

  @override
  State<RecapListPage> createState() => _RecapListPageState();
}

class _RecapListPageState extends State<RecapListPage> {
  Future<List<MonthlyRecap>>? _load;

  @override
  void initState() {
    super.initState();
    _load = RecapService.lastTwelve();
  }

  void _reload() => setState(() => _load = RecapService.lastTwelve());

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => RecapStrings.t(lang, k);

    return Scaffold(
      appBar: AppBar(title: Text(t('rc_settings'), style: const TextStyle(fontFamily: 'Poppins'))),
      body: FutureBuilder<List<MonthlyRecap>>(
        future: _load,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final list = snap.data!;
          return ListView(
            padding: const EdgeInsets.all(14),
            children: [
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(t('rc_list_empty'),
                      textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Poppins')),
                ),
              for (final r in list)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    leading: const CircleAvatar(
                      backgroundColor: _purple,
                      child: Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 20),
                    ),
                    title: Text('${RecapStrings.monthName(lang, r.month)} ${r.year}',
                        style: const TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w700)),
                    subtitle: Text(
                      [
                        t('rc_month_hours').replaceAll('{h}', r.hours.toStringAsFixed(r.hours >= 10 ? 0 : 1)),
                        if (r.topVideo != null) r.topVideo!.name,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => openRecap(context, r),
                  ),
                ),
              // Test data for trying the Recap (debug builds only).
              if (kDebugMode) ...[
                const SizedBox(height: 20),
                OutlinedButton(
                  onPressed: () async {
                    await RecapLog.addFakeData();
                    _reload();
                  },
                  child: Text(t('rc_debug_add')),
                ),
                TextButton(
                  onPressed: () async {
                    await RecapLog.clearFakeData();
                    _reload();
                  },
                  child: Text(t('rc_debug_clear')),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
