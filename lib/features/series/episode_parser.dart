/// Season / episode read from a file name.
class EpisodeInfo {
  const EpisodeInfo({
    required this.series,
    required this.key,
    required this.season,
    required this.episode,
  });

  /// Display name, e.g. "Mirzapur".
  final String series;

  /// Normalised name for grouping ("mirzapur").
  final String key;
  final int season;
  final int episode;

  String get code =>
      'S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}';

  /// Sort order inside a series.
  int get order => season * 10000 + episode;
}

/// Recognises episodes from names like `Mirzapur.S02E04.1080p.mkv`,
/// `Show 1x05`, `Show Season 2 Episode 3`, `Show Episode 5`, `Show Ep 05`,
/// `Show E05`, `Show भाग 5`. A name with only an episode number counts as
/// season 1; with no series name before it, the folder name is used.
class EpisodeParser {
  EpisodeParser._();

  static final RegExp _sxe = RegExp(
    r'(?:^|[^a-z0-9])s(\d{1,2})\s*[ ._-]?\s*e(?:p)?\s*(\d{1,3})(?![0-9])',
    caseSensitive: false,
  );
  static final RegExp _nxn = RegExp(
    r'(?:^|[^0-9a-z])(\d{1,2})x(\d{1,3})(?![0-9a-z])',
    caseSensitive: false,
  );
  static final RegExp _seasonEpisode = RegExp(
    r'(?:^|[^a-z])season\s*(\d{1,2})\W{0,4}(?:episode|ep|e)\s*(\d{1,3})(?![0-9])',
    caseSensitive: false,
  );
  static final RegExp _episodeOnly = RegExp(
    r'(?:^|[^a-z])(?:episode|ep|e)\s*[ ._#-]?\s*(\d{1,3})(?![0-9])',
    caseSensitive: false,
  );
  static final RegExp _bhag = RegExp(r'(?:भाग|एपिसोड|एपीसोड)\s*[ ._#-]?\s*(\d{1,3})(?![0-9])');

  /// Bits of release names that are never part of a series title.
  static final RegExp _noise = RegExp(
    r'\b(480p|720p|1080p|2160p|4k|uhd|hdr|web[ -]?dl|web[ -]?rip|webrip|hdrip|brrip|bluray|dvdrip|hdtv|'
    r'x264|x265|h ?264|h ?265|hevc|aac|dd5 ?1|10bit|dual audio|multi audio|hindi|tamil|telugu|english|'
    r'esub|esubs|org|proper|repack)\b.*$',
    caseSensitive: false,
  );

  static EpisodeInfo? parse(String fileName, {String? folder}) {
    var name = fileName;
    final dot = name.lastIndexOf('.');
    if (dot > 0 && name.length - dot <= 5) name = name.substring(0, dot);
    name = name.replaceAll(RegExp(r'[._]+'), ' ');

    int? season;
    int? episode;
    int? at;

    for (final re in [_sxe, _seasonEpisode, _nxn]) {
      final m = re.firstMatch(name);
      if (m != null) {
        season = int.parse(m.group(1)!);
        episode = int.parse(m.group(2)!);
        at = m.start;
        break;
      }
    }
    if (episode == null) {
      final m = _episodeOnly.firstMatch(name) ?? _bhag.firstMatch(name);
      if (m != null) {
        season = 1;
        episode = int.parse(m.group(1)!);
        at = m.start;
      }
    }
    if (episode == null || season == null || at == null) return null;
    if (episode == 0 && season == 0) return null;

    var series = _clean(name.substring(0, at));
    if (series.isEmpty && folder != null) series = _clean(folder);
    if (series.isEmpty) return null;

    return EpisodeInfo(
      series: series,
      key: normalise(series),
      season: season,
      episode: episode,
    );
  }

  static String _clean(String s) {
    var out = s
        .replaceAll(RegExp(r'\[[^\]]*\]|\{[^}]*\}'), ' ')
        .replaceAll(_noise, ' ')
        .replaceAll(RegExp(r'\(\s*(19|20)\d{2}\s*\)'), ' ')
        .replaceAll(RegExp(r'\bseason\s*\d{0,2}\s*$', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'[()\-–—:|]+\s*$'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    out = out.replaceAll(RegExp(r'^[\-–—:|\s]+|[\-–—:|\s]+$'), '');
    return out;
  }

  /// Lower case, letters and digits only (any script), single spaces.
  static String normalise(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();
}
