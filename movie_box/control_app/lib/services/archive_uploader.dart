import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// What a film looks like before it goes up, and whether it needs converting.
class FilmProbe {
  const FilmProbe({
    required this.path,
    required this.container,
    required this.videoCodec,
    required this.audioCodec,
    required this.bytes,
    this.durationSeconds,
  });

  final String path;
  final String container;
  final String videoCodec;
  final String audioCodec;
  final int bytes;
  final double? durationSeconds;

  /// Whether this file can be uploaded as-is.
  ///
  /// The bar is not "is it a video" but "will Movie Box play it the moment it
  /// lands". The Archive assigns an uploaded `.mp4` the format `MPEG4`, which
  /// the player accepts; anything else is stored under a format the player
  /// skips until the Archive derives an h.264 of its own, which for a
  /// multi-gigabyte film is hours away. So a film that is already h.264-in-mp4
  /// goes straight up, and everything else is converted first.
  bool get uploadableAsIs =>
      container.contains('mp4') && videoCodec == 'h264' && audioCodec == 'aac';

  String get summary =>
      '$container, $videoCodec/$audioCodec, ${(bytes / (1024 * 1024)).round()} MB';
}

/// Progress of one long-running step, 0..1 where known.
class UploadProgress {
  const UploadProgress(this.stage, this.fraction, [this.detail = '']);

  final String stage;

  /// Null when the step cannot report a fraction, so the UI shows a busy
  /// indicator rather than a bar frozen at zero.
  final double? fraction;
  final String detail;
}

/// Prepares films and publishes them to the Internet Archive.
///
/// This is the write half of Movie Box. The players — Windows, Linux and the
/// television — only ever read, by searching for the operator's tag; nothing
/// they ship carries a credential. The keys live here, on the one machine the
/// operator controls, because an S3 secret inside an app that installs on a
/// customer's TV is a secret anybody can extract and write to your account
/// with.
///
/// The Archive is a public library. Everything published is world-readable and
/// effectively permanent, so this is for films the operator may lawfully
/// redistribute — their own, or works out of copyright. It is not storage.
class ArchiveUploader {
  ArchiveUploader({
    http.Client? httpClient,
    this.ffmpeg = 'ffmpeg',
    this.ffprobe = 'ffprobe',
  }) : _http = httpClient ?? http.Client();

  final http.Client _http;
  final String ffmpeg;
  final String ffprobe;

  /// The Archive's S3-compatible endpoint. Keys come from
  /// <https://archive.org/account/s3.php>.
  static const endpoint = 'https://s3.us.archive.org';

  /// IAS3 does not use AWS SigV4 — it takes the key pair directly. Verified
  /// against the live endpoint: an unauthenticated PUT is refused with
  /// `InvalidAccessKeyId` rather than a signature error.
  static String authHeader(String accessKey, String secretKey) =>
      'LOW $accessKey:$secretKey';

  /// A legal Archive identifier derived from a title.
  ///
  /// Identifiers are permanent and globally unique across the whole Archive,
  /// and may hold only alphanumerics, hyphen, underscore and period. A title
  /// with punctuation or an accent produces a rejected PUT, which is a
  /// confusing failure to hit after uploading several gigabytes.
  static String identifierFor(String title, {String suffix = ''}) {
    var slug = title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    if (slug.isEmpty) slug = 'film';
    if (slug.length > 80) slug = slug.substring(0, 80).replaceAll(RegExp(r'-$'), '');
    return suffix.isEmpty ? slug : '$slug-$suffix';
  }

  /// Reads a film's real container and codecs.
  ///
  /// The extension is not trusted: an `.mp4` holding MPEG-2 video is common in
  /// old collections, and uploading it as though it were ready produces a
  /// title that sits unplayable on every customer's screen.
  Future<FilmProbe?> probe(String path) async {
    final file = File(path);
    if (!file.existsSync()) return null;
    try {
      final result = await Process.run(ffprobe, [
        '-v', 'error',
        '-show_entries', 'format=format_name,duration',
        '-show_entries', 'stream=codec_name,codec_type',
        '-of', 'json',
        path,
      ]);
      if (result.exitCode != 0) return null;
      final decoded = jsonDecode('${result.stdout}') as Map<String, dynamic>;
      final format = (decoded['format'] as Map<String, dynamic>?) ?? {};
      final streams = (decoded['streams'] as List?) ?? const [];

      String codecOf(String type) {
        for (final s in streams.whereType<Map<String, dynamic>>()) {
          if (s['codec_type'] == type) return '${s['codec_name']}';
        }
        return '';
      }

      return FilmProbe(
        path: path,
        container: '${format['format_name'] ?? ''}',
        videoCodec: codecOf('video'),
        audioCodec: codecOf('audio'),
        bytes: file.lengthSync(),
        durationSeconds: double.tryParse('${format['duration']}'),
      );
    } catch (_) {
      return null;
    }
  }

  /// Converts a film to streamable h.264-in-mp4.
  ///
  /// `+faststart` moves the index to the front so playback can begin before
  /// the whole file has arrived — without it a two-gigabyte film buffers from
  /// the end before it shows a frame, which looks like a broken player rather
  /// than a missing flag.
  Future<File?> transcode(
    FilmProbe film,
    String outputPath, {
    void Function(UploadProgress)? onProgress,
  }) async {
    final process = await Process.start(ffmpeg, [
      '-y',
      '-i', film.path,
      '-c:v', 'libx264',
      '-preset', 'veryfast',
      '-crf', '21',
      '-c:a', 'aac',
      '-b:a', '128k',
      '-movflags', '+faststart',
      '-progress', 'pipe:1',
      '-nostats',
      outputPath,
    ]);

    // ffmpeg reports out_time_ms on stdout under -progress; turning that into
    // a fraction needs the duration, which probe already has.
    final total = film.durationSeconds;
    process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((
      line,
    ) {
      if (!line.startsWith('out_time_ms=')) return;
      final micros = int.tryParse(line.substring('out_time_ms='.length).trim());
      if (micros == null || total == null || total <= 0) return;
      final done = (micros / 1000000) / total;
      onProgress?.call(
        UploadProgress('Converting', done.clamp(0, 1).toDouble()),
      );
    });
    await process.stderr.drain<void>();

    final code = await process.exitCode;
    if (code != 0) return null;
    final out = File(outputPath);
    return out.existsSync() && out.lengthSync() > 0 ? out : null;
  }

  /// Publishes one prepared file as a new Archive item.
  ///
  /// Returns the identifier on success and null on failure. The metadata
  /// headers matter as much as the bytes: `mediatype:movies` is what puts it
  /// in front of a film search at all, and the subject tag is how the player
  /// finds it without being told an email address.
  Future<String?> upload({
    required File file,
    required String identifier,
    required String title,
    required String accessKey,
    required String secretKey,
    required String subjectTag,
    String? year,
    String licenseUrl = 'https://creativecommons.org/publicdomain/mark/1.0/',
    void Function(UploadProgress)? onProgress,
  }) async {
    final bytes = file.lengthSync();
    final uri = Uri.parse('$endpoint/$identifier/${p.basename(file.path)}');

    final request = http.StreamedRequest('PUT', uri)
      ..headers.addAll({
        'authorization': authHeader(accessKey, secretKey),
        // Creates the item on this first PUT rather than needing a separate
        // call to make it.
        'x-amz-auto-make-bucket': '1',
        'x-archive-meta-mediatype': 'movies',
        'x-archive-meta-collection': 'opensource_movies',
        'x-archive-meta-title': title,
        'x-archive-meta-subject': subjectTag,
        'x-archive-meta-licenseurl': licenseUrl,
        if (year != null && year.isNotEmpty) 'x-archive-meta-year': year,
        // Helps the Archive place a large item on a server with room.
        'x-archive-size-hint': '$bytes',
        'content-type': 'video/mp4',
        'content-length': '$bytes',
      });

    var sent = 0;
    final feeding = file.openRead().listen(
      (chunk) {
        request.sink.add(chunk);
        sent += chunk.length;
        onProgress?.call(
          UploadProgress(
            'Uploading',
            bytes == 0 ? null : sent / bytes,
            '${(sent / (1024 * 1024)).round()} of ${(bytes / (1024 * 1024)).round()} MB',
          ),
        );
      },
      onDone: () => request.sink.close(),
      onError: (_) => request.sink.close(),
    );

    try {
      final response = await _http.send(request);
      final body = await response.stream.bytesToString();
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return identifier;
      }
      onProgress?.call(
        UploadProgress('Failed', null, _readableError(response.statusCode, body)),
      );
      return null;
    } catch (e) {
      onProgress?.call(UploadProgress('Failed', null, '$e'));
      return null;
    } finally {
      await feeding.cancel();
    }
  }

  /// Puts a poster into an item that already exists.
  ///
  /// The Archive derives its own thumbnail from a video frame, which for most
  /// films is a black frame from the opening seconds. An uploaded image is
  /// used instead, and it is what Movie Box shows on the card, so this is the
  /// difference between a wall of black rectangles and a shelf that looks like
  /// a shelf.
  ///
  /// Separate from [upload] because the item must exist first, and because a
  /// failed poster is not a failed film — the title is already published and
  /// playable, and saying otherwise would be untrue.
  Future<bool> uploadPoster({
    required File poster,
    required String identifier,
    required String accessKey,
    required String secretKey,
    void Function(UploadProgress)? onProgress,
  }) async {
    final ext = p.extension(poster.path).toLowerCase();
    final type = switch (ext) {
      '.png' => 'image/png',
      '.gif' => 'image/gif',
      '.webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    // A predictable name so a re-upload replaces the poster rather than
    // littering the item with several.
    final name = 'poster$ext';
    final bytes = poster.lengthSync();

    try {
      final response = await _http.put(
        Uri.parse('$endpoint/$identifier/$name'),
        headers: {
          'authorization': authHeader(accessKey, secretKey),
          'content-type': type,
          'content-length': '$bytes',
        },
        body: await poster.readAsBytes(),
      );
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      onProgress?.call(
        ok
            ? const UploadProgress('Poster', 1, 'poster uploaded')
            : UploadProgress(
                'Poster',
                null,
                _readableError(response.statusCode, response.body),
              ),
      );
      return ok;
    } catch (e) {
      onProgress?.call(UploadProgress('Poster', null, '$e'));
      return false;
    }
  }

  /// Turns the Archive's XML error into something an operator can act on.
  ///
  /// The raw body is an XML blob; the two failures worth naming are the ones
  /// an operator will actually hit — wrong keys, and an identifier somebody
  /// else already holds.
  static String _readableError(int status, String body) {
    if (body.contains('InvalidAccessKeyId') || status == 403) {
      return 'The Archive rejected those keys. Check them at '
          'archive.org/account/s3.php.';
    }
    if (body.contains('BucketAlreadyExists')) {
      return 'That identifier is already taken on archive.org. Identifiers are '
          'permanent and shared by everyone, so try a more specific title.';
    }
    final code = RegExp(r'<Code>([^<]+)</Code>').firstMatch(body)?.group(1);
    return code == null ? 'Upload failed ($status).' : '$code ($status)';
  }

  void close() => _http.close();
}
