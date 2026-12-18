/// A tiny, dependency-free hook so features outside the theme system can hear
/// about app-theme changes without importing it (and vice versa).
///
/// * The themes feature calls [ThemeBridge.notify] at start-up and whenever the
///   active app theme (or light/dark) changes.
/// * Listeners (e.g. the home-screen widgets) call [ThemeBridge.addListener].
///   A listener added after a notify immediately receives the last snapshot.
class ThemeBridge {
  ThemeBridge._();

  static final List<void Function(ThemeColorsSnapshot)> _listeners = [];
  static ThemeColorsSnapshot? _last;

  /// The most recent snapshot, or null before the theme system started.
  static ThemeColorsSnapshot? get current => _last;

  static void addListener(void Function(ThemeColorsSnapshot) listener) {
    _listeners.add(listener);
    final last = _last;
    if (last != null) {
      try {
        listener(last);
      } catch (_) {}
    }
  }

  static void removeListener(void Function(ThemeColorsSnapshot) listener) {
    _listeners.remove(listener);
  }

  static void notify(ThemeColorsSnapshot snapshot) {
    if (_last == snapshot) return;
    _last = snapshot;
    for (final l in List.of(_listeners)) {
      try {
        l(snapshot);
      } catch (_) {}
    }
  }
}

/// Plain ARGB ints so the snapshot can be handed to Android code as-is.
class ThemeColorsSnapshot {
  const ThemeColorsSnapshot({
    required this.themeId,
    required this.isDark,
    required this.background,
    required this.backgroundEnd,
    required this.card,
    required this.text,
    required this.textSecondary,
    required this.accent,
    required this.onAccent,
  });

  final String themeId;
  final bool isDark;
  final int background;
  final int backgroundEnd;
  final int card;
  final int text;
  final int textSecondary;
  final int accent;
  final int onAccent;

  Map<String, Object> toMap() => {
        'themeId': themeId,
        'isDark': isDark,
        'background': background,
        'backgroundEnd': backgroundEnd,
        'card': card,
        'text': text,
        'textSecondary': textSecondary,
        'accent': accent,
        'onAccent': onAccent,
      };

  @override
  bool operator ==(Object other) =>
      other is ThemeColorsSnapshot &&
      other.themeId == themeId &&
      other.isDark == isDark &&
      other.background == background &&
      other.backgroundEnd == backgroundEnd &&
      other.card == card &&
      other.text == text &&
      other.textSecondary == textSecondary &&
      other.accent == accent &&
      other.onAccent == onAccent;

  @override
  int get hashCode => Object.hash(themeId, isDark, background, backgroundEnd,
      card, text, textSecondary, accent, onAccent);
}
