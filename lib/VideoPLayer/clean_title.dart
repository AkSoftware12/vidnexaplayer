/// Turns a raw video file name into a short, readable title for the
/// player's top bar:
///
///   `Aryabhatt_Ka_Zero_(2026)_720p_10bit_DS4K_JHS_WEBRip_x265.mkv`
///     → `Aryabhatt Ka Zero (2026)`
///   `Mirzapur.S02E04.1080p.AMZN.WEB-DL.DDP5.1.H.264-JHS.mkv`
///     → `Mirzapur S02E04`
///
/// A release name is cut at its first quality/release tag (resolution,
/// codec, source, audio…), which drops the release group after it too.
/// Names that do not look like release names only lose their extension
/// and `_`/`.` separators. When nothing is left, the raw name comes back.
String cleanTitle(String raw) {
  final original = raw.trim();
  var s = original.replaceFirst(_ext, '');

  // Site prefixes, [ ] { } blocks, and tags that contain a dot ("DDP5.1",
  // "H.264", "2.5GB", "HDR10+") must go before dots become spaces.
  final pre = s.replaceFirst(_site, '').replaceAll(_dotted, ' ');
  var release = pre != s;

  // `_` always; `.` between words, except in short numbers ("Part 2.5").
  s = pre
      .replaceAll('_', ' ')
      .replaceAllMapped(_decimal, (m) => '${m[1]}\u0001${m[2]}')
      .replaceAll(_wordDot, ' ')
      .replaceAll('\u0001', '.')
      .replaceAll(_innerPlus, ' ')
      // "(720p)", "(Hindi Dubbed)" — parentheses holding only tags.
      .replaceAllMapped(_paren, (m) {
        final words = m[1]!.trim().split(_spaces);
        if (words.every(_isTag)) {
          release = true;
          return ' ';
        }
        return m[0]!;
      })
      // "S2 E4", "s02e04", "2x04" → "S02E04".
      .replaceAllMapped(_episode, (m) =>
          'S${(m[1] ?? m[3])!.padLeft(2, '0')}E${(m[2] ?? m[4])!.padLeft(2, '0')}');

  var t = s.split(_spaces).where((w) => w.isNotEmpty).toList();
  bool isEp(String w) => _epToken.hasMatch(w);
  bool isYear(String w) => _year.hasMatch(_bare(w));
  if (t.any(isEp)) release = true;

  final cut = t.indexWhere(_isJunk);
  if (cut >= 0) {
    release = true;
    final head = t.sublist(0, cut);
    if (head.any((w) => _word.hasMatch(w))) {
      // Keep an episode code / year that only shows up after the cut.
      final tail = t.sublist(cut);
      t = [
        ...head,
        if (!head.any(isEp)) ...tail.where(isEp),
        if (!head.any(isYear)) ...tail.where(isYear).take(1),
      ];
    } else {
      // Junk came first ("1080p Movie"): drop tag words one by one.
      t.removeWhere(_isJunk);
    }
  }

  if (release) {
    // "Movie 2019 Hindi" → "Movie 2019".
    while (t.isNotEmpty && (_isTag(t.last) || !_word.hasMatch(t.last))) {
      t.removeLast();
    }
    // A year that is not the first word becomes "(2026)".
    for (var i = 1; i < t.length; i++) {
      if (isYear(t[i])) t[i] = '(${_bare(t[i])})';
    }
  }

  final out = t
      .join(' ')
      .replaceAll(_emptyParen, ' ')
      .replaceAll(_spaces, ' ')
      .replaceAll(_edges, '');
  return _word.hasMatch(out) ? out : raw;
}

bool _isJunk(String w) => _bare(w).toLowerCase().split('-').any(_junk.hasMatch) ||
    _junk.hasMatch(_bare(w).toLowerCase());

bool _isTag(String w) => _isJunk(w) || _lang.hasMatch(_bare(w).toLowerCase());

String _bare(String w) => w.replaceAll(_wrap, '');

final _spaces = RegExp(r'\s+');
final _word = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _ext = RegExp(
    r'\.(mp4|mkv|avi|mov|webm|flv|wmv|m4v|3gp|ts|m2ts|mts|mpe?g|vob|ogv|rmvb|f4v)$',
    caseSensitive: false);
final _site = RegExp(
    r'^\s*(www\.\S+?\.[a-z]{2,4}|\S+\.(com|net|org|in|to|mx|me))\s*[-–_:|]+\s*',
    caseSensitive: false);
final _dotted = RegExp(
    r'\[[^\]]*\]|\{[^}]*\}|HDR10\+|(?<![a-z0-9])('
    r'((DDP|DD\+?|E?AC-?3|AAC|DTS(-HD)?(\.?MA)?|TrueHD|Atmos)[ .]?)?[1-9]\.[01](ch)?'
    r'|[HX]\.26[45]|\d+(\.\d+)? ?[MG]B)(?![a-z0-9])',
    caseSensitive: false);
final _decimal = RegExp(r'(?<![\d.])(\d{1,2})\.(\d{1,2})(?![\d.a-zA-Z])');
final _wordDot = RegExp(r'(?<=[^\s.])\.(?=[^\s.])');
final _innerPlus = RegExp(r'(?<=[^\s+])\+(?=[^\s+])');
final _paren = RegExp(r'\(([^()]*\S[^()]*)\)');
final _emptyParen = RegExp(r'\(\s*\)');
final _episode = RegExp(
    r'(?<![a-z0-9])(?:S(\d{1,2}) ?E(\d{1,3})|(\d{1,2})x(\d{2,3}))(?!\d)',
    caseSensitive: false);
final _epToken = RegExp(r'^S\d\d(E\d{2,3})*$');
final _year = RegExp(r'^(19[3-9]\d|20[0-4]\d)$');
final _wrap = RegExp(r'^[(\[{,]+|[)\]},]+$');
final _edges = RegExp(r'^[\s\-–_:|,.]+|[\s\-–_:|,]+$');

final _junk = RegExp(
    r'^(\d{3,4}[pi]|\d{3,4}x\d{3,4}|[248]k|(8|10|12)-?bits?|\d{2,3}fps|\d\d?ch'
    r'|hdr(10)?|uhd|fhd|qhd|hq|sdr|dv|dovi|ds4k'
    r'|x26[45]|h26[45]|hevc|avc|xvid|divx|av1|vp9'
    r'|web-?rip|web-?dl|webhd|hdrip|blu-?ray|br-?rip|bdrip|dvdrip|dvdscr|hdtv|tvrip'
    r'|camrip|hdcam|hdts|hdtc|predvd|remux|amzn|nf|dsnp|hmax|atvp|zee5|sonyliv'
    r'|aac|e?ac3|ddp5?|dd5|dts|truehd|atmos|flac|opus'
    r'|[em]subs?|dual|multi|proper|repack'
    r'|jhs|yts|yify|rarbg|ettv|eztv|psa|pahe|galaxyrg|tgx|qxr|vegamovies'
    r'|mkvcinemas|hdhub4u|katmoviehd|filmyzilla|tamilmv|tamilrockers)$');

final _lang = RegExp(
    r'^(hindi|english|tamil|telugu|malayalam|kannada|bengali|bangla|marathi'
    r'|punjabi|gujarati|urdu|korean|japanese|hin|eng|tam|tel|mal|kan|ben'
    r'|audio|org|original|dub(bed)?|हिंदी|हिन्दी)$');
