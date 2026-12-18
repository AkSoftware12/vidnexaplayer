import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../NotifyListeners/LanguageProvider/language_provider.dart';
import '../../VideoPLayer/4kPlayer/4k_player.dart';
import 'tv_home_tab.dart';
import 'tv_library.dart';
import 'tv_music.dart';
import 'tv_photos.dart';
import 'tv_ui.dart';

/// "41 GB", "650 MB".
String tvBytes(int b) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = b.toDouble();
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v >= 10 || i == 0 ? v.round() : v.toStringAsFixed(1)} ${units[i]}';
}

/// One place to play from: a pendrive, or the TV's own storage (with the
/// files whose drive could not be told apart).
class _Store {
  const _Store(this.name, this.roots, this.drive);
  final String name;
  final List<String?> roots;
  final bool drive;
  String get key => roots.join('|');
}

/// "USB / Folders": a message while a pendrive is in, a big card per
/// storage (and Network link), then the folders of the chosen one —
/// videos, songs and photos, each opening in its own player.
class TvUsbTab extends StatefulWidget {
  const TvUsbTab({super.key, required this.onPlay});
  final TvPlay onPlay;

  @override
  State<TvUsbTab> createState() => _TvUsbTabState();
}

class _TvUsbTabState extends State<TvUsbTab> {
  String? _storeKey;
  TvMediaFolder? _folder;

  @override
  void dispose() {
    TvBack.handler = null;
    super.dispose();
  }

  List<_Store> _stores(String lang) {
    final lib = TvLibrary.instance;
    return [
      for (final d in lib.drives) _Store(d.label, [d.path], true),
      _Store(TvStrings.t(lang, 'tv_storage_tv'), [for (final r in lib.roots) if (!r.removable) r.path, null], false),
    ];
  }

  void _openFolder(TvMediaFolder? f) {
    setState(() => _folder = f);
    TvBack.handler = f == null
        ? null
        : () {
            _openFolder(null);
            return true;
          };
  }

  Future<void> _networkLink(String lang) async {
    final url = await showDialog<String>(context: context, builder: (_) => _UrlDialog(lang: lang));
    if (url == null || url.trim().isEmpty || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'VideoPlayerScreen'),
        builder: (_) => FullScreenVideoPlayerFixed(initialUrl: url.trim()),
      ),
    );
  }

  void _openItem(List<TvMedia> items, int i) {
    final m = items[i];
    if (m.video) {
      final videos = [for (final v in items) if (v.video) v];
      widget.onPlay(videos, videos.indexOf(m));
    } else if (m.audio) {
      final songs = [for (final s in items) if (s.audio) s];
      tvPlaySongs(context, songs, songs.indexOf(m), _folder?.name ?? '');
    } else {
      final photos = [
        for (final p in items)
          if (p.image) TvPhoto(id: p.id, name: p.title, date: DateTime.fromMillisecondsSinceEpoch(p.modified), path: p.path),
      ];
      openTvPhotos(context, photos, photos.indexWhere((p) => p.id == m.id), title: _folder?.name ?? '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LocaleProvider>().locale.languageCode;
    String t(String k) => TvStrings.t(lang, k);
    final lib = TvLibrary.instance;
    final stores = _stores(lang);
    // A pendrive taken out: never keep showing (or opening) its folders.
    final store = stores.where((s) => s.key == _storeKey).firstOrNull ?? stores.first;
    final folders = [for (final r in store.roots) ...lib.foldersOn(r)];
    if (_folder != null && !folders.any((f) => f.path == _folder!.path)) {
      _folder = null;
      TvBack.handler = null;
    }
    final drive = lib.drives.firstOrNull;

    String counts(List<TvMedia> items) {
      final v = items.where((m) => m.video).length;
      final a = items.where((m) => m.audio).length;
      final p = items.where((m) => m.image).length;
      return [
        if (v > 0) t('tv_videos_n').replaceAll('{n}', '$v'),
        if (a > 0) t('tv_songs_n').replaceAll('{n}', '$a'),
        if (p > 0) t('tv_photos_n').replaceAll('{n}', '$p'),
      ].join(' · ');
    }

    Widget card(String title, String sub, VoidCallback onTap, {bool selected = false}) => SizedBox(
          width: 440,
          child: TvFocusable(
            radius: 34,
            onTap: onTap,
            child: Container(
              height: 186,
              padding: const EdgeInsets.symmetric(horizontal: 34),
              color: selected ? kTvPurple : kTvCard,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tvStyle(34, weight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: tvStyle(24, color: Colors.white70)),
              ]),
            ),
          ),
        );

    Widget row(String title, String sub, VoidCallback onTap, {IconData? icon}) => Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: TvFocusable(
            radius: 30,
            scale: 1.02,
            onTap: onTap,
            child: Container(
              color: kTvCard,
              padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 26),
              child: Row(children: [
                if (icon != null) ...[Icon(icon, color: Colors.white, size: 38), const SizedBox(width: 20)],
                Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tvStyle(32, weight: FontWeight.w700))),
                Text(sub, style: tvStyle(26, color: Colors.white70)),
              ]),
            ),
          ),
        );

    final open = _folder;
    return ListView(clipBehavior: Clip.none, padding: const EdgeInsets.fromLTRB(4, 4, 30, 60), children: [
      if (drive != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 26),
          child: TvFocusable(
            radius: 40,
            scale: 1.02,
            onTap: () {
              setState(() => _storeKey = drive.path);
              _openFolder(null);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              decoration: BoxDecoration(
                color: const Color(0xFF1D3A63),
                border: Border.all(color: const Color(0xFF34D399), width: 2),
                borderRadius: BorderRadius.circular(40),
              ),
              child: Text(
                t('tv_usb_in').replaceAll('{name}', drive.label).replaceAll('{n}', '${lib.videoCountOn(drive.path)}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tvStyle(30),
              ),
            ),
          ),
        ),
      Text(t('tv_where'), style: tvStyle(52, weight: FontWeight.w800)),
      SizedBox(
        height: 250,
        child: TvRow(
          child: ListView(scrollDirection: Axis.horizontal, clipBehavior: Clip.none, padding: const EdgeInsets.symmetric(vertical: 30), children: [
            for (final s in stores) ...[
              card(
                s.name,
                [
                  t('tv_videos_n').replaceAll('{n}', '${s.roots.fold<int>(0, (n, r) => n + lib.videoCountOn(r))}'),
                  if (s.drive) tvBytes([for (final m in lib.items) if (m.root == s.roots.first) m.size].fold<int>(0, (a, b) => a + b)),
                ].join(' · '),
                () {
                  setState(() => _storeKey = s.key);
                  _openFolder(null);
                },
                selected: s.key == store.key,
              ),
              const SizedBox(width: 26),
            ],
            card(t('tv_network'), t('tv_network_sub'), () => _networkLink(lang)),
          ]),
        ),
      ),
      const SizedBox(height: 16),
      if (open == null) ...[
        Text(t('tv_drive_folders').replaceAll('{name}', store.drive ? t('tv_pendrive') : store.name),
            style: tvStyle(48, weight: FontWeight.w800)),
        const SizedBox(height: 26),
        if (folders.isEmpty) Text(t('tv_empty'), style: kTvMuted),
        for (final f in folders) row(f.name, counts(f.items), () => _openFolder(f), icon: Icons.folder_rounded),
      ] else ...[
        Text(open.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: tvStyle(48, weight: FontWeight.w800)),
        const SizedBox(height: 26),
        for (final (i, m) in open.items.indexed)
          row(
            m.video ? m.display : m.name,
            m.duration > Duration.zero ? tvClock(m.duration) : (m.image ? tvBytes(m.size) : ''),
            () => _openItem(open.items, i),
            icon: m.video ? Icons.play_circle_rounded : (m.audio ? Icons.music_note_rounded : Icons.photo_rounded),
          ),
      ],
    ]);
  }
}

/// "Network link": type or paste a URL (the TV's own keyboard comes up).
class _UrlDialog extends StatefulWidget {
  const _UrlDialog({required this.lang});
  final String lang;

  @override
  State<_UrlDialog> createState() => _UrlDialogState();
}

class _UrlDialogState extends State<_UrlDialog> {
  final TextEditingController _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String t(String k) => TvStrings.t(widget.lang, k);
    return AlertDialog(
      backgroundColor: const Color(0xFF230A7A),
      title: Text(t('tv_network'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: 520,
        child: TextField(
          controller: _c,
          autofocus: true,
          keyboardType: TextInputType.url,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(hintText: t('tv_url_hint'), hintStyle: const TextStyle(color: Colors.white54)),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('tv_cancel'), style: const TextStyle(color: Colors.white70))),
        TextButton(
          onPressed: () => Navigator.pop(context, _c.text),
          child: Text(t('tv_play'), style: const TextStyle(color: kTvYellow, fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }
}
