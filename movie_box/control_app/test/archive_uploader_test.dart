import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:movie_box_control/services/archive_uploader.dart';

/// What decides whether a film reaches a customer's screen.
///
/// Two of these run real ffmpeg, because the interesting failures are not in
/// the Dart. A film that uploads successfully and sits unplayable is the
/// failure mode this whole app exists to avoid, and only an actual probe of an
/// actual file can tell the difference.
void main() {
  group('identifierFor', () {
    // Archive identifiers are permanent and global. A rejected PUT after
    // several gigabytes have gone up is an expensive way to learn that a
    // colon is not allowed.
    test('strips punctuation an identifier may not hold', () {
      expect(
        ArchiveUploader.identifierFor('The Kid: A Comedy! (1921)'),
        'the-kid-a-comedy-1921',
      );
    });

    test('collapses runs and trims the edges', () {
      expect(ArchiveUploader.identifierFor('  a   --  b  '), 'a-b');
    });

    test('never returns empty, whatever it is given', () {
      expect(ArchiveUploader.identifierFor('!!!'), 'film');
      expect(ArchiveUploader.identifierFor(''), 'film');
    });

    test('caps the length without leaving a trailing hyphen', () {
      final id = ArchiveUploader.identifierFor('word ' * 40);
      expect(id.length, lessThanOrEqualTo(80));
      expect(id.endsWith('-'), isFalse);
    });

    test('a suffix keeps two films of the same name apart', () {
      expect(
        ArchiveUploader.identifierFor('Nosferatu', suffix: '1922'),
        'nosferatu-1922',
      );
    });
  });

  group('auth', () {
    // IAS3 takes the key pair directly rather than an AWS SigV4 signature.
    // Checked against the live endpoint: an unauthenticated PUT comes back
    // InvalidAccessKeyId, not a signature error.
    test('uses the LOW scheme, not SigV4', () {
      expect(ArchiveUploader.authHeader('KEY', 'SECRET'), 'LOW KEY:SECRET');
    });
  });

  group('uploadableAsIs', () {
    FilmProbe probe(String container, String video, String audio) => FilmProbe(
      path: '/x',
      container: container,
      videoCodec: video,
      audioCodec: audio,
      bytes: 1,
    );

    test('h264 in mp4 goes straight up', () {
      expect(probe('mov,mp4,m4a', 'h264', 'aac').uploadableAsIs, isTrue);
    });

    test('an mp4 holding mpeg2 does not', () {
      // The extension lies more often than you would like. The Archive files
      // this under a format the player skips, so it would upload cleanly and
      // never appear.
      expect(probe('mov,mp4,m4a', 'mpeg2video', 'aac').uploadableAsIs, isFalse);
    });

    test('matroska and avi do not, whatever the codec', () {
      expect(probe('matroska,webm', 'h264', 'aac').uploadableAsIs, isFalse);
      expect(probe('avi', 'mpeg4', 'mp3').uploadableAsIs, isFalse);
    });
  });

  group('upload failures say something useful', () {
    late Directory tmp;
    late File film;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('mbc');
      film = File('${tmp.path}/f.mp4')..writeAsBytesSync(List.filled(64, 0));
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    Future<String> messageFor(int status, String body) async {
      var seen = '';
      final uploader = ArchiveUploader(
        httpClient: MockClient.streaming(
          (request, bodyStream) async => http.StreamedResponse(
            Stream.value(body.codeUnits),
            status,
          ),
        ),
      );
      await uploader.upload(
        file: film,
        identifier: 'x',
        title: 'X',
        accessKey: 'k',
        secretKey: 's',
        subjectTag: 't',
        onProgress: (p) {
          if (p.stage == 'Failed') seen = p.detail;
        },
      );
      return seen;
    }

    test('bad keys name where to get new ones', () async {
      final msg = await messageFor(
        403,
        '<Error><Code>InvalidAccessKeyId</Code></Error>',
      );
      expect(msg, contains('archive.org/account/s3.php'));
    });

    test('a taken identifier explains why it cannot be reused', () async {
      final msg = await messageFor(
        409,
        '<Error><Code>BucketAlreadyExists</Code></Error>',
      );
      expect(msg, contains('permanent'));
    });
  });

  group('against real ffmpeg', () {
    late Directory tmp;

    setUpAll(() => tmp = Directory.systemTemp.createTempSync('mbc-ff'));
    tearDownAll(() => tmp.deleteSync(recursive: true));

    test('probe reads the real container and codecs', () async {
      if (!haveFfmpeg) return;
      final src = '${tmp.path}/src.avi';
      Process.runSync(ffmpegPath, [
        '-y', '-f', 'lavfi', '-i', 'testsrc=duration=2:size=320x180:rate=25',
        '-f', 'lavfi', '-i', 'sine=frequency=440:duration=2',
        '-c:v', 'mpeg4', '-c:a', 'aac', src,
      ]);

      final film = await ArchiveUploader().probe(src);
      expect(film, isNotNull);
      expect(film!.container, contains('avi'));
      expect(film.videoCodec, 'mpeg4');
      expect(
        film.uploadableAsIs,
        isFalse,
        reason: 'an avi must be converted, or it lands unplayable',
      );
    });

    test('transcode produces h264-in-mp4 that probe then accepts', () async {
      if (!haveFfmpeg) return;
      final src = '${tmp.path}/src2.avi';
      Process.runSync(ffmpegPath, [
        '-y', '-f', 'lavfi', '-i', 'testsrc=duration=2:size=320x180:rate=25',
        '-f', 'lavfi', '-i', 'sine=frequency=440:duration=2',
        '-c:v', 'mpeg4', '-c:a', 'aac', src,
      ]);

      final uploader = ArchiveUploader();
      final before = await uploader.probe(src);
      final out = await uploader.transcode(before!, '${tmp.path}/out.mp4');
      expect(out, isNotNull, reason: 'ffmpeg reported failure');

      final after = await uploader.probe(out!.path);
      expect(after!.videoCodec, 'h264');
      expect(after.audioCodec, 'aac');
      expect(
        after.uploadableAsIs,
        isTrue,
        reason: 'the whole point of converting is that the result is one the '
            'player accepts the moment it lands',
      );
    });
  });
}

String get ffmpegPath => 'ffmpeg';

/// Skip the ffmpeg-backed tests where the binary is absent rather than
/// failing: a contributor without ffmpeg should still be able to run the
/// suite, and CI installs it.
bool get haveFfmpeg =>
    Process.runSync('which', ['ffmpeg']).exitCode == 0 &&
    Process.runSync('which', ['ffprobe']).exitCode == 0;
