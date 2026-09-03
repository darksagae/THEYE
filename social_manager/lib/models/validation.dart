import 'platform.dart';

/// One reason a target cannot go out, in words an operator can act on.
///
/// Not a bool. "Invalid" tells somebody nothing at 6am; "Instagram takes JPEG
/// only, and this is a PNG" tells them what to do.
class PostProblem {
  const PostProblem(this.platform, this.field, this.message, {this.fatal = true});

  final Platform platform;

  /// `caption`, `media`, `schedule`, `account` — what to highlight.
  final String field;
  final String message;

  /// A fatal problem blocks scheduling. A non-fatal one is a warning the
  /// operator may proceed past — a TikTok post while the client is unaudited
  /// will publish, it will just publish privately, and refusing to let them
  /// try would be us overruling a decision that is theirs.
  final bool fatal;

  @override
  String toString() => '${platform.label}: $message';
}

/// A piece of media as the validator sees it. Deliberately not the database
/// row — these rules are pure and testable without a database.
typedef MediaFacts = ({
  String filename,
  int bytes,
  int width,
  int height,
  bool isVideo,
});

/// Everything that can be known about a target before anything is sent.
///
/// **This is the whole point of the composer.** A PNG aimed at Instagram, a
/// caption 400 characters over, a video post with no video — all of it is
/// knowable while somebody is sitting there typing, and none of it is
/// recoverable at the moment the post was supposed to go out. The platforms
/// answer late and answer badly; this answers early.
class PostValidator {
  const PostValidator._();

  static List<PostProblem> check({
    required PlatformPolicy policy,
    required String caption,
    required List<MediaFacts> media,
    DateTime? scheduledFor,
    DateTime? now,
    int postsInWindow = 0,
    bool accountConnected = true,
    bool platformAudited = true,
  }) {
    final problems = <PostProblem>[];
    final p = policy.platform;

    if (!accountConnected) {
      problems.add(PostProblem(
        p,
        'account',
        'No ${p.label} account is connected.',
      ));
    }

    // ------------------------------------------------------------- caption
    if (caption.trim().isEmpty && !policy.needsMedia && media.isEmpty) {
      problems.add(PostProblem(p, 'caption', 'Nothing to post.'));
    }
    // Characters, not bytes. An emoji is one character to a person and four
    // bytes to a computer, and the platform counts the way the person does.
    final length = caption.runes.length;
    if (length > policy.captionLimit) {
      problems.add(PostProblem(
        p,
        'caption',
        'Caption is $length characters; ${p.label} allows '
        '${policy.captionLimit}. Trim ${length - policy.captionLimit}.',
      ));
    }

    // --------------------------------------------------------------- media
    if (policy.needsMedia && media.isEmpty) {
      problems.add(PostProblem(
        p,
        'media',
        '${p.label} will not accept a post with no media.',
      ));
    }

    for (final m in media) {
      if (m.isVideo) continue; // video rules are a separate, later job
      final ext = _extension(m.filename);

      if (!policy.imageFormats.contains(ext)) {
        problems.add(PostProblem(
          p,
          'media',
          '${m.filename} is ${ext.isEmpty ? 'of unknown type' : '.$ext'}; '
          '${p.label} accepts ${policy.imageFormats.join(', ')}.',
        ));
      }
      if (m.bytes > policy.maxImageBytes) {
        problems.add(PostProblem(
          p,
          'media',
          '${m.filename} is ${_mb(m.bytes)}; ${p.label} allows '
          '${_mb(policy.maxImageBytes)}.',
        ));
      }
      // A zero dimension means nobody has measured it yet, which is not the
      // same as a picture zero pixels wide. Not knowing is not a failure.
      if (m.width > 0 && m.height > 0) {
        final aspect = m.width / m.height;
        if (aspect < policy.minAspect || aspect > policy.maxAspect) {
          problems.add(PostProblem(
            p,
            'media',
            '${m.filename} is ${aspect.toStringAsFixed(2)}:1; ${p.label} '
            'accepts ${policy.minAspect.toStringAsFixed(2)}:1 to '
            '${policy.maxAspect.toStringAsFixed(2)}:1.',
          ));
        }
      }
    }

    // ------------------------------------------------------------ schedule
    final when = scheduledFor;
    if (when != null) {
      final reference = now ?? DateTime.now();
      if (when.isBefore(reference)) {
        problems.add(PostProblem(
          p,
          'schedule',
          'That time has passed.',
        ));
      }
    }

    // ---------------------------------------------------------- daily caps
    if (postsInWindow >= policy.dailyCap) {
      problems.add(PostProblem(
        p,
        'schedule',
        '${p.label} allows ${policy.dailyCap} posts per '
        '${policy.capWindow.inHours} hours and $postsInWindow are already '
        'queued in that window.',
      ));
    }

    // TikTok's audit state is a warning, not a refusal. It will publish; it
    // will publish privately. That is the operator's call to make.
    if (p == Platform.tiktok && !platformAudited) {
      problems.add(PostProblem(
        p,
        'account',
        'This TikTok client is not audited, so the post will be visible only '
        'to the account owner, and at most five accounts a day may post.',
        fatal: false,
      ));
    }

    return problems;
  }

  /// Whether [check] found anything that should stop a schedule.
  static bool blocks(List<PostProblem> problems) =>
      problems.any((p) => p.fatal);

  static String _extension(String filename) {
    final dot = filename.lastIndexOf('.');
    if (dot < 0 || dot == filename.length - 1) return '';
    return filename.substring(dot + 1).toLowerCase();
  }

  static String _mb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
}
