import 'package:flutter/services.dart';

import '../models/platform.dart';

/// Phase one's publish button, and it is honest about what it is.
///
/// Nothing here talks to Facebook, Instagram, YouTube or TikTok. Publishing
/// through their APIs needs credentials the operator has not supplied yet and,
/// for TikTok, an audit that has not happened — so rather than ship a Publish
/// button that fails at six in the morning, this copies the caption to the
/// clipboard and points the operator at the right composer.
///
/// It is a smaller feature than an API integration and a much larger one than
/// nothing: the caption has already been written, validated against that
/// platform's real limits, and paired with media that will actually be
/// accepted. What is left is a paste.
///
/// When the worker lands in phase two this becomes the fallback rather than
/// the only path, and it stays for the case it will always be needed for: a
/// platform whose token has died at the moment somebody needs the post out.
class Handoff {
  const Handoff._();

  /// Where each platform's own composer lives.
  ///
  /// Deep links rather than app launches: every one of these opens in a
  /// browser, works on Windows and Linux alike, and needs no integration.
  /// TikTok has no web composer worth linking to — uploads go through the
  /// phone app or the creator centre — so it gets the centre.
  static String composerUrl(Platform platform) => switch (platform) {
    Platform.facebook => 'https://www.facebook.com/latest/posts/composer',
    Platform.instagram => 'https://www.instagram.com/',
    Platform.youtube => 'https://studio.youtube.com/',
    Platform.tiktok => 'https://www.tiktok.com/tiktokstudio/upload',
  };

  /// What to tell somebody once the caption is on the clipboard.
  ///
  /// Platform-specific because the next step genuinely differs: Instagram
  /// cannot be posted to from a desktop browser at all, and saying so here
  /// saves the operator finding out on the website.
  static String instructionFor(Platform platform) => switch (platform) {
    Platform.facebook =>
      'Caption copied. Open your Page, paste, and attach the media from the '
          'folder shown below.',
    Platform.instagram =>
      'Caption copied. Instagram does not accept posts from a desktop '
          'browser — send the media to your phone, or wait for the connected '
          'publishing in a later release.',
    Platform.youtube =>
      'Caption copied. Open YouTube Studio, upload the video, and paste into '
          'the description.',
    Platform.tiktok =>
      'Caption copied. Open TikTok Studio, upload the video, and paste into '
          'the caption.',
  };

  /// Puts the caption where a paste will find it.
  static Future<void> copyCaption(String caption) =>
      Clipboard.setData(ClipboardData(text: caption));
}
