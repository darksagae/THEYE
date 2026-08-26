/// The four platforms, and what each of them will and will not accept.
///
/// Every number in this file came out of `build/RESEARCH/social-platforms.md`
/// and every one of them has moved in the last eighteen months. They live here
/// as **defaults that seed an editable `policy` table**, never as the values
/// the app actually checks against — read the row, not the constant. The same
/// reasoning makes grade bands rows rather than constants in the school
/// products, and for the same reason: a limit written into a release is wrong
/// in whichever month the platform changes its mind.
library;

/// Which platform an account belongs to.
///
/// Stored as the `id` string, not the enum index. An index would renumber the
/// day somebody alphabetises this list, and silently repoint every saved
/// account at the wrong platform.
enum Platform {
  facebook('facebook', 'Facebook', 'Pages only'),
  instagram('instagram', 'Instagram', 'Professional accounts only'),
  youtube('youtube', 'YouTube', 'Channel'),
  tiktok('tiktok', 'TikTok', 'Creator account');

  const Platform(this.id, this.label, this.accountNote);

  final String id;
  final String label;

  /// What kind of account this platform will actually let you post to. Shown
  /// on the connect screen, because "it doesn't work" is usually "that is a
  /// personal profile and Meta removed that capability years ago".
  final String accountNote;

  static Platform? byId(String id) {
    for (final p in Platform.values) {
      if (p.id == id) return p;
    }
    return null;
  }
}

/// What a platform accepts, as data.
///
/// Seeds the `policy` table on first run. The app reads the table.
class PlatformPolicy {
  const PlatformPolicy({
    required this.platform,
    required this.captionLimit,
    required this.dailyCap,
    required this.capWindow,
    required this.imageFormats,
    required this.maxImageBytes,
    required this.minAspect,
    required this.maxAspect,
    required this.needsMedia,
    required this.note,
  });

  final Platform platform;

  /// Characters. Facebook's is enormous; TikTok's is not.
  final int captionLimit;

  /// How many posts the platform will accept in [capWindow].
  final int dailyCap;

  /// Instagram counts its 100 over a **moving** 24 hours, not a calendar day.
  /// Storing the window rather than assuming midnight is the difference
  /// between a cap that is right and one that is right until 11pm.
  final Duration capWindow;

  /// Lower-case extensions, without the dot. Instagram's list is one item
  /// long and that is not a simplification.
  final List<String> imageFormats;
  final int maxImageBytes;

  /// Width ÷ height. Instagram rejects anything outside 4:5 to 1.91:1 —
  /// a portrait phone photo at 9:16 is 0.5625 and does not qualify.
  final double minAspect;
  final double maxAspect;

  /// TikTok and YouTube are video platforms: a caption on its own is not a
  /// post. Facebook will happily publish text alone.
  final bool needsMedia;

  /// Shown in the composer when a rule bites.
  final String note;

  static const facebook = PlatformPolicy(
    platform: Platform.facebook,
    captionLimit: 63206,
    dailyCap: 50,
    capWindow: Duration(hours: 24),
    imageFormats: ['jpg', 'jpeg', 'png', 'gif'],
    maxImageBytes: 4 * 1024 * 1024,
    minAspect: 0.1,
    maxAspect: 10,
    needsMedia: false,
    note: 'Pages only. Personal profiles cannot be posted to by any API.',
  );

  /// The strictest of the four, and the only one whose limits are this narrow
  /// by design rather than by neglect.
  static const instagram = PlatformPolicy(
    platform: Platform.instagram,
    captionLimit: 2200,
    dailyCap: 100,
    capWindow: Duration(hours: 24),
    imageFormats: ['jpg', 'jpeg'],
    maxImageBytes: 8 * 1024 * 1024,
    minAspect: 0.8, // 4:5
    maxAspect: 1.91, // 1.91:1
    needsMedia: true,
    note:
        'JPEG only, 8MB, between 4:5 and 1.91:1. Media must also be reachable '
        'at a public URL — Instagram fetches it rather than accepting bytes.',
  );

  static const youtube = PlatformPolicy(
    platform: Platform.youtube,
    captionLimit: 5000,
    dailyCap: 100,
    capWindow: Duration(hours: 24),
    imageFormats: ['jpg', 'jpeg', 'png'],
    maxImageBytes: 2 * 1024 * 1024,
    minAspect: 0.1,
    maxAspect: 10,
    needsMedia: true,
    note: '100 uploads a day. Thumbnails are images; the post itself is video.',
  );

  static const tiktok = PlatformPolicy(
    platform: Platform.tiktok,
    captionLimit: 2200,
    dailyCap: 15,
    capWindow: Duration(hours: 24),
    imageFormats: ['jpg', 'jpeg', 'webp'],
    maxImageBytes: 20 * 1024 * 1024,
    minAspect: 0.1,
    maxAspect: 10,
    needsMedia: true,
    note:
        'Until the API client is audited, posts are private and only five '
        'accounts a day may post at all.',
  );

  static const defaults = <PlatformPolicy>[
    facebook,
    instagram,
    youtube,
    tiktok,
  ];

  static PlatformPolicy forPlatform(Platform p) =>
      defaults.firstWhere((d) => d.platform == p);
}
