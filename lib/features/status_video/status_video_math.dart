/// Pure rules behind "Photo → Status video" (no Flutter, unit-tested).
library;

/// WhatsApp status limit.
const int kStatusMaxMs = 30000;

/// "Each photo" choices, in seconds.
const List<int> kStatusSecondsChoices = [2, 3, 5];

const int kStatusMinPhotos = 2;
const int kStatusMaxPhotos = 20;

/// 720×1280 at ~2 Mbps: about 8 MB for 30 s, fine for a status.
const int kStatusVideoBitrate = 2000000;

/// Gallery album (Movies/Vidnexa Status) the videos are saved in.
const String kStatusAlbum = 'Vidnexa Status';

/// The motion on each photo. [name] is what the Android side expects.
enum StatusEffect { zoom, fade, slide }

int statusTotalMs(int photos, int perPhotoMs) => photos * perPhotoMs;

/// The longest "each photo" time that keeps [photos] photos within 30 s:
/// [chosenMs] when it already fits, else the longest of 5 / 3 / 2 s that
/// fits, else (more than 15 photos) an even split rounded down to 0.1 s.
int fitPerPhotoMs(int photos, int chosenMs) {
  if (photos <= 0 || photos * chosenMs <= kStatusMaxMs) return chosenMs;
  for (final s in kStatusSecondsChoices.reversed) {
    if (photos * s * 1000 <= kStatusMaxMs) return s * 1000;
  }
  return (kStatusMaxMs ~/ photos) ~/ 100 * 100;
}

/// "3" for whole seconds, "1.5" otherwise.
String secondsLabel(int ms) =>
    ms % 1000 == 0 ? '${ms ~/ 1000}' : (ms / 1000).toStringAsFixed(1);
