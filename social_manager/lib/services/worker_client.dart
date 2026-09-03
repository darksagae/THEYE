import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'worker_config.dart';

/// What the worker said about one target.
class WorkerOutcome {
  const WorkerOutcome({
    required this.id,
    required this.targetId,
    required this.state,
    required this.externalPostId,
    required this.message,
  });

  final int id;
  final int targetId;
  final String state;
  final String externalPostId;
  final String message;

  static WorkerOutcome? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = raw['id'];
    final targetId = raw['target_id'];
    if (id is! int || targetId is! int) return null;
    return WorkerOutcome(
      id: id,
      targetId: targetId,
      state: (raw['state'] ?? '') as String,
      externalPostId: (raw['external_post_id'] ?? '') as String,
      message: (raw['message'] ?? '') as String,
    );
  }
}

class WorkerHealth {
  const WorkerHealth({required this.graphVersion, required this.mediaPublicBase});
  final String graphVersion;
  final String mediaPublicBase;

  /// The single most common way to deploy this wrong is to leave the media
  /// base at its placeholder. Instagram then fetches from a domain that does
  /// not exist and every post fails with a message about media rather than
  /// about configuration.
  bool get mediaLooksConfigured =>
      mediaPublicBase.startsWith('http') &&
      !mediaPublicBase.contains('example.invalid');
}

/// Talks to `social_worker`.
///
/// Two rules, both borrowed from `movie_box/lib/services/tmdb_client.dart`
/// because they earned their place there:
///
///  * **The `http.Client` is injectable**, so the tests exercise this without
///    a network.
///  * **Everything degrades to null.** No worker configured, no connection, a
///    timeout, a 401 or a body that will not parse all return null or an empty
///    list. A desktop that cannot reach its worker is a desktop that cannot
///    hand off — never a desktop that crashes, and never one that silently
///    marks something sent.
class WorkerClient {
  WorkerClient({required this.config, http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  final WorkerConfig config;
  final http.Client _http;

  static const _timeout = Duration(seconds: 20);

  bool get enabled => config.isConfigured;

  Uri _uri(String path, [Map<String, String>? query]) => Uri.parse(
    '${config.baseUrl.replaceAll(RegExp(r'/+$'), '')}$path',
  ).replace(queryParameters: query);

  Map<String, String> get _headers => {
    'authorization': 'Bearer ${config.installToken}',
  };

  Future<WorkerHealth?> health() async {
    final body = await _get('/v1/health');
    if (body == null) return null;
    return WorkerHealth(
      graphVersion: (body['graphVersion'] ?? '') as String,
      mediaPublicBase: (body['mediaPublicBase'] ?? '') as String,
    );
  }

  /// The accounts the worker actually holds credentials for.
  ///
  /// The desktop's own `channels` table is a list of what a post *could* be
  /// aimed at. This is the list of what can actually be published to, and when
  /// the two disagree the worker is right.
  Future<List<Map<String, dynamic>>> channels() async {
    final body = await _get('/v1/channels');
    final list = body?['channels'];
    if (list is! List) return const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  /// Uploads media and returns the public URL Meta will fetch it from.
  Future<({String id, String url})?> uploadMedia(String path) async {
    if (!enabled) return null;
    final file = File(path);
    if (!await file.exists()) return null;

    try {
      final request = http.MultipartRequest('POST', _uri('/v1/media'))
        ..headers.addAll(_headers)
        ..files.add(await http.MultipartFile.fromPath('file', path));
      final response = await http.Response.fromStream(
        await request.send().timeout(_timeout),
      );
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body);
      if (body is! Map<String, dynamic>) return null;
      final id = body['id'];
      final url = body['url'];
      if (id is! String || url is! String) return null;
      return (id: id, url: url);
    } catch (_) {
      return null;
    }
  }

  /// Hands one target to the worker.
  ///
  /// [idempotencyKey] is the desktop's own key, so that a hand-off whose reply
  /// was lost and is sent again produces the same job rather than a second
  /// copy of the post. The worker enforces it with a UNIQUE index and reports
  /// `duplicate: true`, which is a success and not a problem.
  Future<String?> enqueue({
    required int targetId,
    required String workerChannelRef,
    required String caption,
    required List<String> mediaIds,
    required DateTime scheduledFor,
    required String idempotencyKey,
  }) async {
    final body = await _post('/v1/jobs', {
      'target_id': targetId,
      'channel_id': workerChannelRef,
      'caption': caption,
      'media_ids': mediaIds,
      'scheduled_for': scheduledFor.toUtc().toIso8601String(),
      'idempotency_key': idempotencyKey,
    });
    final id = body?['job_id'];
    return id is String ? id : null;
  }

  /// Asks the worker to drop a job.
  ///
  /// Returns false when the worker refused because the job is already in
  /// flight — which the queue screen shows as a warning rather than silently
  /// treating as cancelled, because the post may be about to appear.
  Future<bool> cancel(String jobId) async {
    if (!enabled) return false;
    try {
      final response = await _http
          .delete(_uri('/v1/jobs/$jobId'), headers: _headers)
          .timeout(_timeout);
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Everything that has happened since [since]. Append-only and monotonic.
  Future<List<WorkerOutcome>> outcomes({required int since}) async {
    final body = await _get('/v1/outcomes', {'since': '$since'});
    final list = body?['outcomes'];
    if (list is! List) return const [];
    return list.map(WorkerOutcome.fromJson).whereType<WorkerOutcome>().toList();
  }

  String connectUrl(String platform) =>
      '${config.baseUrl.replaceAll(RegExp(r'/+$'), '')}/connect/$platform';

  // ------------------------------------------------------------------ plumbing

  Future<Map<String, dynamic>?> _get(
    String path, [
    Map<String, String>? query,
  ]) async {
    if (!enabled) return null;
    try {
      final response = await _http
          .get(_uri(path, query), headers: _headers)
          .timeout(_timeout);
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body);
      return body is Map<String, dynamic> ? body : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _post(String path, Object body) async {
    if (!enabled) return null;
    try {
      final response = await _http
          .post(
            _uri(path),
            headers: {..._headers, 'content-type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(_timeout);
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  void close() => _http.close();
}
