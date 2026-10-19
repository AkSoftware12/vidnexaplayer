/// Which media a gallery read returns.
///
/// [images] is the default everywhere on purpose: the tools (duplicates, junk,
/// enhance, filters, collage, search index) decode what they read as pictures
/// and must never be handed a video. Only the browsing surfaces — the Photos
/// tab and album pages — ask for [all] or [videos].
enum GalleryKind { images, all, videos }

/// The Photos tab's filter chips.
enum GalleryFilter { all, videos, favourites, screenshots }
