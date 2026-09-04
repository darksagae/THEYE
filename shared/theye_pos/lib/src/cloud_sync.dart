import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common/sqlite_api.dart';

import 'cloud_commands.dart';
import 'cloud_mirror.dart';
import 'features.dart';

/// Mirrors a product's local SQLite database to the company's portal, where the
/// control app and the dashboard read it.
///
/// This is the online half of every product's two replicas. The rule it exists
/// to keep is that the offline half never waits for it: the app writes to
/// SQLite first and always, and this pushes afterwards. Losing the internet
/// costs you the mirror, never the till.
///
/// ## Why this speaks HTTPS and not Postgres
///
/// It used to open the company's Postgres directly, which meant every till held
/// a connection string that could read *and drop* that database — in plain
/// text, in `pos_profile.json`, beside the SMTP password, on a machine sitting
/// on a shop counter.
///
/// Now it binds once with the manager's portal password and keeps a token. The
/// token is scoped to one machine, an owner can revoke it from the control
/// app, and it can only ever write to its own company's database because the
/// portal takes that from the token's claims and never from anything this code
/// sends. It is the model `nsb-access` has been running.
///
/// The other half of that move is that the portal composes the SQL. This posts
/// the shape it reads from `PRAGMA table_info` and the rows; every decision
/// that can be got wrong — the conflict target, the DDL, whether a table may be
/// stored at all — is made server-side, where a bad client build cannot route
/// around it.
///
/// ## The allowlist is still the safety mechanism
///
/// [configure] takes an explicit list of tables and there is no way to ask for
/// "all of them". That is not a convenience:
///
///  * `produce_system` has a table called `accounts` that is its **staff**
///    table — username, password_hash and password_plain — under a name that
///    collides with the chart of accounts. Enumerating `sqlite_master` would
///    upload plaintext staff passwords on the first sync.
///  * `social_manager.channels` holds OAuth account linkage, and `worker_sync`
///    is the handoff to the publishing worker.
///  * every product's `staff` table holds credentials.
///
/// The portal refuses these too, on the same rules. Both checks exist because
/// either alone is one mistaken build away from being the only one.
class CloudSync extends ChangeNotifier {
  CloudSync._();
  static final CloudSync instance = CloudSync._();

  static Future<Database> Function()? _database;
  static List<CloudTable>? _tables;
  static String Function()? _portalUrl;
  static String Function()? _token;
  static String Function()? _machineId;
  static bool Function()? _enabled;
  static String Function()? _siteId;
  static String Function()? _siteName;

  /// Wires the sync to one product. Call once, in `main`, like
  /// `Ledger.configure`.
  ///
  /// [tables] is the allowlist and must name only tables that exist — a name
  /// that does not resolve throws rather than being skipped, because a table
  /// silently not syncing looks exactly like a table with no rows.
  static void configure({
    required Future<Database> Function() database,
    required List<CloudTable> tables,
    required String Function() portalUrl,
    required String Function() token,
    required String Function() machineId,
    required bool Function() enabled,
    required String Function() siteId,
    String Function()? siteName,
  }) {
    _database = database;
    _tables = List.unmodifiable(tables);
    _portalUrl = portalUrl;
    _token = token;
    _machineId = machineId;
    _enabled = enabled;
    _siteId = siteId;
    _siteName = siteName ?? siteId;
  }

  /// The seven tables every product has, from `PosCoreSchema`.
  ///
  /// `staff` is not among them and never will be. `shifts` is not append-only:
  /// it is updated on sign-out, so a watermark would never carry `logout_at`.
  static const coreTables = [
    CloudTable('shifts'),
    CloudTable('drawer_reconciliations'),
    CloudTable('expenses', appendOnly: true),
    CloudTable('audit_log', appendOnly: true),
    CloudTable('accounts'),
    CloudTable('journal_entries', appendOnly: true),
    CloudTable('journal_lines', appendOnly: true),
  ];

  /// Sent with every request so the portal can tell one till from another, and
  /// so a token stolen from one machine is not enough to speak as the company.
  static const machineHeader = 'x-theye-machine';

  final http.Client _http = http.Client();
  Timer? _timer;

  bool _syncing = false;
  DateTime? _lastSyncAt;
  DateTime? _lastAttemptAt;
  String? _lastError;
  int _lastRowCount = 0;
  final List<String> _refused = [];

  bool get syncing => _syncing;
  DateTime? get lastSyncAt => _lastSyncAt;
  DateTime? get lastAttemptAt => _lastAttemptAt;
  String? get lastError => _lastError;
  int get lastRowCount => _lastRowCount;

  /// Tables the portal declined, with its reason. Surfaced rather than
  /// swallowed: a refusal is usually a product naming a table it should not,
  /// and that is worth reading.
  List<String> get refusedTables => List.unmodifiable(_refused);

  bool get configured => _database != null;

  /// Whether a push would do anything: the company chose an online mode, and
  /// this machine has been bound.
  bool get enabled => configured && (_enabled?.call() ?? false) && isBound;

  String get portalUrl => (_portalUrl?.call() ?? '').trim();
  /// A token to use instead of this machine's, for one call.
  ///
  /// Only `pullAsGuest` sets it, and it always puts it back — including on the
  /// way out of a throw. Leaving it set would have the host machine syncing as
  /// whoever last borrowed the counter.
  String? _borrowedToken;

  String get _bearer =>
      (_borrowedToken ?? _token?.call() ?? '').trim();

  /// A till is bound when it knows its portal *and* holds a token for it.
  bool get isBound => portalUrl.isNotEmpty && _bearer.isNotEmpty;

  /// Retained under its old name so settings screens keep compiling; a portal
  /// address is what there is to have now.
  bool get hasUrl => portalUrl.isNotEmpty;

  String get siteId {
    final s = (_siteId?.call() ?? '').trim();
    return s.isEmpty ? 'main' : s;
  }

  String get machineId {
    final m = (_machineId?.call() ?? '').trim();
    return m.isEmpty ? siteId : m;
  }

  /// A short line for a status badge. Written to be readable by whoever is
  /// standing at the till, not by whoever wrote the sync.
  ///
  /// The version this replaces surfaced nothing at all, so an uplink that had
  /// been failing for a week looked exactly like one that was working.
  String get statusLine {
    if (!configured) return 'Cloud backup is not set up for this product.';
    if (!(_enabled?.call() ?? false)) return 'Offline mode — nothing is sent.';
    if (portalUrl.isEmpty) {
      return 'Online mode is on, but no portal address has been set. '
          'Nothing is being backed up.';
    }
    if (_bearer.isEmpty) {
      return 'This machine has not been linked to the portal yet. '
          'Sign in under Settings to link it.';
    }
    if (_syncing) return 'Sending…';
    final err = _lastError;
    if (err != null) {
      final since = _lastSyncAt;
      return since == null
          ? 'Never reached the portal. $err'
          : 'Failing since ${_ago(since)}. $err';
    }
    final at = _lastSyncAt;
    if (at == null) return 'Not sent yet.';
    return 'Backed up ${_ago(at)}.';
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    return '${d.inDays} days ago';
  }

  // ------------------------------------------------------------- transport

  Uri _endpoint(String path) {
    final base = portalUrl.endsWith('/')
        ? portalUrl.substring(0, portalUrl.length - 1)
        : portalUrl;
    return Uri.parse('$base$path');
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $_bearer',
        machineHeader: machineId,
      };

  /// POSTs JSON and returns the decoded body, or throws with the portal's own
  /// message — which is written for the person at the till, so passing it
  /// through beats replacing it with a status code.
  Future<Map<String, dynamic>> _post(String path, Object body) async {
    final res = await _http
        .post(_endpoint(path), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 30));
    final decoded = res.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400) {
      throw Exception(decoded['error'] ?? 'Portal returned ${res.statusCode}');
    }
    return decoded;
  }

  /// GETs JSON, with the same error handling as [_post].
  Future<Map<String, dynamic>> _get(String path) async {
    final res = await _http
        .get(_endpoint(path), headers: _headers)
        .timeout(const Duration(seconds: 30));
    final decoded = res.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400) {
      throw Exception(decoded['error'] ?? 'Portal returned ${res.statusCode}');
    }
    return decoded;
  }

  /// Links this machine to a company. The one call that takes a password, and
  /// the only one that does not need a token.
  ///
  /// Returns `null` on success, or a message to show. The caller stores
  /// [token] through whatever config the product uses; this class only reads
  /// it back through the accessor given to [configure].
  Future<({String? error, String? token, String? companyName})> bind({
    required String portal,
    required String username,
    required String password,
    String machineName = '',
  }) async {
    final base = portal.trim().endsWith('/')
        ? portal.trim().substring(0, portal.trim().length - 1)
        : portal.trim();
    if (base.isEmpty) {
      return (error: 'Enter the portal address first', token: null, companyName: null);
    }
    try {
      final res = await _http
          .post(
            Uri.parse('$base/api/sync/bind-machine'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'username': username,
              'password': password,
              'machineId': machineId,
              'machineName': machineName,
              'site': siteId,
            }),
          )
          .timeout(const Duration(seconds: 30));
      final body = res.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode >= 400) {
        return (
          error: (body['error'] ?? 'Could not link this machine') as String,
          token: null,
          companyName: null,
        );
      }
      return (
        error: null,
        token: body['token'] as String?,
        companyName: body['companyName'] as String?,
      );
    } catch (e) {
      return (error: _clean(e), token: null, companyName: null);
    }
  }

  Future<void> close() async {
    _timer?.cancel();
    _timer = null;
    _http.close();
  }

  /// Proves the portal is reachable and this machine is still bound, without
  /// sending any data. An empty command queue is a successful round trip.
  Future<String?> test() async {
    if (portalUrl.isEmpty) return 'Set the portal address first';
    if (_bearer.isEmpty) return 'Link this machine to the portal first';
    try {
      final res = await _http
          .get(_endpoint('/api/sync/commands'), headers: _headers)
          .timeout(const Duration(seconds: 30));
      if (res.statusCode >= 400) {
        final body = res.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(res.body) as Map<String, dynamic>;
        return (body['error'] ?? 'Portal returned ${res.statusCode}') as String;
      }
      return null;
    } catch (e) {
      return _clean(e);
    }
  }

  // ------------------------------------------------------------- schedule

  /// Pushes on a timer as well as after a sale.
  ///
  /// The version this replaces only ever fired after a completed sale, so a
  /// till that recorded expenses, shifts and a drawer count but sold nothing
  /// all day uploaded nothing all day — and neither did a product with no
  /// sales at all, which is four of the thirteen.
  void startPeriodic([Duration every = const Duration(minutes: 10)]) {
    _timer?.cancel();
    _timer = Timer.periodic(every, (_) => syncQuietly());
  }

  void stopPeriodic() {
    _timer?.cancel();
    _timer = null;
  }

  /// The round trip: send what this machine did, then fetch what was done
  /// for it elsewhere.
  ///
  /// **Push first, always.** A pull writes with `ConflictAlgorithm.replace`,
  /// so pulling before pushing can overwrite a local row that has not gone up
  /// yet — the work would be lost on the machine that did it, silently, and
  /// the cloud would never have had it either.
  ///
  /// This is what makes the replica two-way. Before it, `pullAll` existed and
  /// was called by nothing but its own tests: everything a person did on the
  /// web or at somebody else's counter reached the cloud and stopped there.
  ///
  /// **Drain first**, before the push, so that anything a handler writes goes
  /// up in the same cycle rather than waiting ten minutes for the next one. An
  /// expense entered on the web is then at the counter and back on the web
  /// inside one round trip.
  Future<void> syncQuietly() async {
    await drainQuietly();
    await pushQuietly();
    await pullQuietly();
    await featuresQuietly();
  }

  /// Brings down which features this company may use.
  ///
  /// Last in the cycle on purpose: it is the least urgent of the four, and a
  /// portal that is up enough to answer the other three has already proved
  /// itself. Silent like the rest, because an offline till keeps the switches
  /// it last heard -- see [Features] for why that is the safe direction.
  Future<void> featuresQuietly() async {
    if (!enabled || _syncing) return;
    try {
      await fetchFeatures();
    } catch (_) {
      // Offline is normal, and the cache is what makes that survivable.
    }
  }

  /// Asks the portal which features are allowed, and caches the answer.
  Future<void> fetchFeatures() async {
    if (!configured) return;
    if (portalUrl.isEmpty || _bearer.isEmpty) return;
    final answer = await _get('/api/sync/features');
    final raw = (answer['features'] as Map?) ?? const {};
    await Features.instance.applyFromPortal({
      for (final entry in raw.entries)
        '${entry.key}': entry.value == true,
    });
  }

  /// Fire-and-forget. Never throws, so a caller in a payment path cannot be
  /// broken by the network.
  Future<void> pushQuietly() async {
    if (!enabled || _syncing) return;
    try {
      await pushAll();
    } catch (_) {
      // Offline is normal. The next run catches up; that is the whole point of
      // an upsert-based mirror.
    }
  }

  /// The other direction, equally quiet.
  ///
  /// Scoped to this machine's own site by `pullAll`'s default, so what comes
  /// down is work done *as this machine* from somewhere else — the web, or a
  /// guest session at another counter. Rows this machine authored are never in
  /// the answer, which is what makes `replace` safe.
  Future<void> pullQuietly() async {
    if (!enabled || _syncing) return;
    try {
      await pullAll();
    } catch (_) {
      // Offline is normal, and a failed pull costs nothing: the watermark is
      // only advanced by a page that actually arrived.
    }
  }

  // --------------------------------------------------------------- drain

  /// Set by a `resync` instruction, honoured by the next push.
  ///
  /// A flag rather than the handler calling [pushAll] itself, because the
  /// handler runs inside the drain and a push started from there would collide
  /// with the one [syncQuietly] is about to make — `_syncing` would refuse one
  /// of them and which one is a matter of timing.
  bool _fullPushPending = false;

  /// Whether the owner has asked this machine to re-send everything.
  bool get fullPushPending => _fullPushPending;

  /// Fire-and-forget, like its two neighbours.
  Future<void> drainQuietly() async {
    if (!enabled || _syncing) return;
    try {
      await drainCommands();
    } catch (_) {
      // Offline is normal, and an undrained queue costs nothing: nothing is
      // acknowledged, so every instruction is still there next time.
    }
  }

  /// Collects the instructions addressed to this machine and carries them out.
  ///
  /// The queue has existed since the portal was written and **nothing has ever
  /// read it**. `test()` fetched it to prove the portal was reachable and threw
  /// the rows away without acknowledging them, which meant the one thing that
  /// wrote to it — a password reset, which queues `sync_users` — never reached
  /// a counter. Somebody could reset their password on the web, be told it had
  /// worked, and still be refused at the till.
  ///
  /// Only what was actually carried out is acknowledged. An instruction this
  /// build does not recognise, or one whose handler threw, stays in the queue:
  /// the portal will offer it again, and an older till meeting a newer
  /// instruction leaves it for the update rather than swallowing it.
  ///
  /// Returns how many were carried out, or throws with the portal's message.
  Future<int> drainCommands() async {
    if (!configured) return 0;
    if (portalUrl.isEmpty || _bearer.isEmpty) return 0;

    final answer = await _get('/api/sync/commands');
    final raw = ((answer['commands'] as List?) ?? [])
        .cast<Map<String, dynamic>>();
    if (raw.isEmpty) return 0;

    final local = await _database!();
    final done = <int>[];
    final unknown = <String>{};

    for (final json in raw) {
      final command = CloudCommand.fromJson(json);
      try {
        if (await _applyCommand(local, command)) {
          done.add(command.id);
        } else {
          unknown.add(command.name);
        }
      } catch (e) {
        // One instruction that cannot be carried out must not stop the rest:
        // a malformed expense would otherwise block the sign-out queued behind
        // it for ever.
        _lastError = '${command.name}: ${_clean(e)}';
      }
    }

    if (unknown.isNotEmpty) {
      _lastError = 'This version does not know how to '
          '${unknown.join(', ')} — update the app';
    }

    if (done.isNotEmpty) {
      // Acknowledged in one call after the fact. If this reply is lost the
      // portal offers them again and the command log answers the repeat,
      // which is why that log exists.
      await _post('/api/sync/commands', {'ids': done});
      notifyListeners();
    }
    return done.length;
  }

  /// The two instructions that are about the sync itself rather than about the
  /// product's data, then everything [CloudCommands] knows.
  Future<bool> _applyCommand(Database local, CloudCommand command) async {
    if (command.name == 'resync') {
      if (await CloudCommands.alreadyApplied(local, command.id)) return true;
      await forgetProgress();
      _fullPushPending = true;
      await CloudCommands.markApplied(local, command.id);
      return true;
    }
    return CloudCommands.apply(local, command);
  }

  // ----------------------------------------------------------------- push

  /// Mirrors every allowed table. Returns `null` on success, or the error.
  ///
  /// [full] ignores the resume watermarks and re-sends everything. That is the
  /// repair path: if the cloud copy is ever doubted, one full push makes it
  /// right, because every statement is an upsert.
  Future<String?> pushAll({bool full = false}) async {
    if (_syncing) return 'A sync is already running';
    // An owner who asked for a re-send from the control app or the web gets
    // one whether or not this particular caller asked for a full push.
    full = full || _fullPushPending;
    if (!configured) return 'Cloud sync is not configured for this product';
    if (portalUrl.isEmpty) return 'Set the portal address first';
    if (_bearer.isEmpty) return 'Link this machine to the portal first';

    _syncing = true;
    _lastError = null;
    _lastAttemptAt = DateTime.now();
    _lastRowCount = 0;
    _refused.clear();
    notifyListeners();

    try {
      final local = await _database!();

      // Every shape in one call, so the portal creates and migrates the whole
      // set before any rows arrive. It answers with what it will accept.
      final shapes = <Map<String, Object?>>[];
      final mirrors = <String, TableMirror>{};
      for (final table in _tables!) {
        final mirror = await _read(local, table);
        mirrors[table.name] = mirror;
        shapes.add(await _shape(local, table));
      }

      final prepared = await _post('/api/sync/tables', {
        'tables': shapes,
        'site': siteId,
        'siteName': _siteName?.call() ?? siteId,
      });

      final ready = ((prepared['ready'] as List?) ?? []).cast<String>().toSet();
      for (final r in ((prepared['refused'] as List?) ?? [])) {
        final row = r as Map<String, dynamic>;
        _refused.add('${row['table']}: ${row['reason']}');
      }

      for (final table in _tables!) {
        if (!ready.contains(table.name)) continue;
        _lastRowCount +=
            await _push(local, mirrors[table.name]!, table, full: full);
      }

      _lastSyncAt = DateTime.now();
      // Cleared only on a push that finished. A re-send that failed half way
      // is still owed, and clearing it here would leave the cloud copy in the
      // state the owner asked to have repaired.
      _fullPushPending = false;
      return null;
    } catch (e) {
      _lastError = _clean(e);
      return _lastError;
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  // ----------------------------------------------------------------- pull

  /// Brings rows down from the cloud into the local database.
  ///
  /// The direction the sync did not have, and two things need it. A guest
  /// session is the whole product pointed at a throwaway database, which has to
  /// be filled from somewhere. And a person coming back to their own machine
  /// after working elsewhere is the half of "your data follows you" that is not
  /// the push.
  ///
  /// [site] says whose rows to fetch: omitted it means this machine's own,
  /// which is what a guest wants. A machine catching up on work its owner did
  /// elsewhere names the site they did it under, so the two directions never
  /// contend for the same rows.
  ///
  /// Rows are written with `ConflictAlgorithm.replace`. That is the conflict
  /// rule, and it is only safe because of the site scoping above: a row this
  /// machine authored offline is never in the answer, so replace can only ever
  /// overwrite a row with a newer copy of itself.
  Future<String?> pullAll({String? site, bool full = false}) async {
    if (_syncing) return 'A sync is already running';
    if (!configured) return 'Cloud sync is not configured for this product';
    if (portalUrl.isEmpty) return 'Set the portal address first';
    if (_bearer.isEmpty) return 'Link this machine to the portal first';

    _syncing = true;
    _lastError = null;
    _lastAttemptAt = DateTime.now();
    notifyListeners();

    try {
      final local = await _database!();
      for (final table in _tables!) {
        await _pull(local, table, site: site ?? siteId, full: full);
      }
      _lastSyncAt = DateTime.now();
      return null;
    } catch (e) {
      _lastError = _clean(e);
      return _lastError;
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  /// Fills a guest's scratch database from the cloud, under *their* token.
  ///
  /// Not `pullAll`, for two reasons that both matter.
  ///
  /// The token is the guest's own, obtained at sign-in, and is used for this
  /// call only — it is never saved. The host machine's binding is left exactly
  /// as it was, so a visitor cannot leave a credential behind and the owner's
  /// own sync is not disturbed by somebody borrowing the counter.
  ///
  /// And it is always full. A guest's scratch database is new every time; the
  /// host's resume watermarks describe the *host's* progress, and reusing them
  /// would hand the visitor whatever the owner happened to have already
  /// fetched, which is both wrong and unpredictable.
  Future<String?> pullAsGuest({
    required String token,
    required String site,
  }) async {
    if (!configured) return 'Cloud sync is not configured for this product';
    if (portalUrl.isEmpty) return 'Set the portal address first';

    _borrowedToken = token;
    try {
      final local = await _database!();
      for (final table in _tables!) {
        await _pull(local, table, site: site, full: true);
      }
      return null;
    } catch (e) {
      return _clean(e);
    } finally {
      // Always, including on the way out of a throw: leaving the guest's token
      // in place would have the host machine syncing as the visitor.
      _borrowedToken = null;
    }
  }

  /// Pulls one table, a page at a time. Returns how many rows it wrote.
  Future<int> _pull(
    Database local,
    CloudTable table, {
    required String site,
    required bool full,
  }) async {
    // A separate watermark from the push's: they count different things, and
    // sharing one would make a pull look like progress the push had made.
    final key = 'pull:${table.name}';
    var since = full ? 0 : await _watermark(local, key);
    var written = 0;

    while (true) {
      final page = await _get(
        '/api/sync/pull?table=${Uri.encodeQueryComponent(table.name)}'
        '&site=${Uri.encodeQueryComponent(site)}&since=$since',
      );
      final rows = ((page['rows'] as List?) ?? []).cast<Map<String, dynamic>>();
      if (rows.isEmpty) break;

      final batch = local.batch();
      for (final row in rows) {
        // `branch` is the mirror's own column and has no local counterpart —
        // writing it would fail on a table that does not have it, and lie on
        // one that does.
        final local_ = Map<String, Object?>.from(row)..remove(kSiteColumn);
        batch.insert(
          table.name,
          local_,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
      written += rows.length;

      final next = (page['nextSince'] as num?)?.toInt() ?? since;
      if (next == since) break; // Keyless table: one page is all there is.
      since = next;
      await _setWatermark(local, key, since);
    }
    return written;
  }

  /// The local shape of one table, as the portal expects to be told it.
  ///
  /// Quoted: `tables_` and `order` are both real table names in this estate,
  /// and PRAGMA takes an identifier rather than a string.
  Future<Map<String, Object?>> _shape(Database local, CloudTable table) async {
    final info = await local.rawQuery('PRAGMA table_info("${table.name}")');
    return {
      'table': table.name,
      'appendOnly': table.appendOnly,
      'columns': [
        for (final c in info)
          {
            'name': c['name'],
            'type': c['type'] ?? '',
            'pk': (c['pk'] as int?) ?? 0,
          },
      ],
    };
  }

  /// The same read, as a [TableMirror] — which is what decides locally whether
  /// a table can resume and how big a batch may be. The portal re-derives all
  /// of this from the shape; this copy exists so the till can refuse a table
  /// holding credentials before it is ever sent.
  Future<TableMirror> _read(Database local, CloudTable table) async {
    final info = await local.rawQuery('PRAGMA table_info("${table.name}")');
    return TableMirror.fromPragma(
      table.name,
      info,
      appendOnly: table.appendOnly,
    );
  }

  /// Sends one table's rows. Returns how many it sent.
  Future<int> _push(
    Database local,
    TableMirror mirror,
    CloudTable table, {
    required bool full,
  }) async {
    final resuming = mirror.canResume && !full;
    final from = resuming ? await _watermark(local, table.name) : 0;

    final rows = resuming
        ? await local.query(
            table.name,
            where: '"${mirror.resumeColumn}" > ?',
            whereArgs: [from],
            orderBy: '"${mirror.resumeColumn}"',
          )
        : await local.query(table.name);

    final snapshot = mirror.keySource == MirrorKey.snapshot;
    if (rows.isEmpty && !snapshot) return 0;

    final shape = await _shape(local, table);
    final batch = mirror.rowsPerStatement;

    if (rows.isEmpty) {
      // A snapshot table that is now empty still has to say so, or the site's
      // last known rows would stay in the cloud for ever.
      await _post('/api/sync/rows', {
        'table': shape,
        'rows': const [],
        'snapshot': true,
      });
      return 0;
    }

    for (var i = 0; i < rows.length; i += batch) {
      final slice = rows.sublist(
        i,
        i + batch > rows.length ? rows.length : i + batch,
      );
      await _post('/api/sync/rows', {
        'table': shape,
        'rows': slice,
        // Only the first batch clears the site's rows; the rest append to what
        // it just sent.
        'snapshot': snapshot && i == 0,
      });
    }

    if (resuming) {
      final highest = rows.last[mirror.resumeColumn];
      await _setWatermark(local, table.name, (highest as num).toInt());
    }
    return rows.length;
  }

  // ----------------------------------------------------------- watermarks

  /// Where the resume position is kept.
  ///
  /// Local, not in the cloud, and keyed by site as well as table: the position
  /// is a fact about what *this* install has already sent. Asking the portal
  /// would mean a round trip per table to answer a question the till already
  /// knows.
  static const _stateTable = 'cloud_sync_state';

  Future<void> _ensureStateTable(Database local) async {
    await local.execute(
      'CREATE TABLE IF NOT EXISTS $_stateTable('
      'table_name TEXT NOT NULL, site TEXT NOT NULL, '
      'high_water INTEGER NOT NULL DEFAULT 0, '
      'PRIMARY KEY(table_name, site))',
    );
  }

  Future<int> _watermark(Database local, String table) async {
    await _ensureStateTable(local);
    final rows = await local.query(
      _stateTable,
      columns: ['high_water'],
      where: 'table_name = ? AND site = ?',
      whereArgs: [table, siteId],
      limit: 1,
    );
    if (rows.isEmpty) return 0;
    return (rows.first['high_water'] as num).toInt();
  }

  Future<void> _setWatermark(Database local, String table, int value) async {
    await _ensureStateTable(local);
    await local.insert(
      _stateTable,
      {'table_name': table, 'site': siteId, 'high_water': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Forgets every resume position, so the next push re-sends everything.
  ///
  /// The other half of the repair path, for when the cloud copy has been
  /// truncated or restored from a backup and the watermarks are ahead of it.
  Future<void> forgetProgress() async {
    if (!configured) return;
    final local = await _database!();
    await _ensureStateTable(local);
    await local.delete(_stateTable);
    notifyListeners();
  }

  String _clean(Object e) => e.toString().replaceAll('Exception: ', '');
}
