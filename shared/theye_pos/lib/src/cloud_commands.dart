import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';

/// One instruction from the portal, as it arrives.
class CloudCommand {
  const CloudCommand({
    required this.id,
    required this.name,
    required this.payload,
  });

  /// The portal's `sync_commands.id`. The de-duplication key, and what is sent
  /// back to acknowledge it.
  final int id;
  final String name;
  final Map<String, Object?> payload;

  factory CloudCommand.fromJson(Map<String, dynamic> json) {
    final raw = json['payload'];
    return CloudCommand(
      id: (json['id'] as num).toInt(),
      name: (json['command'] ?? '') as String,
      payload: switch (raw) {
        Map<String, dynamic> m => Map<String, Object?>.from(m),
        // Neon's HTTP driver hands `jsonb` back decoded, but a proxy that
        // re-encodes it would hand back a string. Reading both costs a line.
        String s when s.isNotEmpty =>
          Map<String, Object?>.from(jsonDecode(s) as Map),
        _ => <String, Object?>{},
      },
    );
  }

  double money(String key) {
    final v = payload[key];
    return v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
  }

  String string(String key, [String fallback = '']) {
    final v = payload[key];
    return v == null ? fallback : '$v';
  }
}

/// What a handler does with one. Throwing means "not carried out", and an
/// instruction that was not carried out is not acknowledged, so it comes back.
typedef CloudCommandHandler = Future<void> Function(
  Database local,
  CloudCommand command,
);

/// The instructions this install knows how to carry out.
///
/// ## Why there is a registry rather than a switch
///
/// Two of the four are product-specific in a way the shared package cannot
/// guess. `sync_users` writes into a staff table whose columns differ between
/// the thirteen — `staff`, `accounts`, `users`, with `password_hash` under
/// three names — and `sign_out` has to reach whatever the product's session
/// object is. Those arrive as hooks the product sets in `main`. The two that
/// only touch tables `PosCoreSchema` guarantees are registered here for
/// everybody.
///
/// ## An unknown instruction is left in the queue
///
/// Not acknowledged, not discarded. An older build that meets an instruction a
/// newer portal knows about should leave it for the update rather than swallow
/// it — and a person who asked for something and got no error is owed the
/// something.
class CloudCommands {
  CloudCommands._();

  static final Map<String, CloudCommandHandler> _handlers = {
    'record_expense': _recordExpense,
  };

  /// Registers a handler, replacing any of the same name. Products call this
  /// in `main`, beside `CloudSync.configure`.
  static void register(String name, CloudCommandHandler handler) {
    _handlers[name] = handler;
  }

  static bool knows(String name) => _handlers.containsKey(name);

  /// For tests, which must not inherit a handler another test registered.
  static void resetForTest() {
    _handlers
      ..clear()
      ..['record_expense'] = _recordExpense;
  }

  /// An expense entered on the web, written with this machine's own id.
  ///
  /// The whole reason a web write is an instruction rather than an INSERT: the
  /// mirror is keyed on `(branch, id)` and the id space belongs to this
  /// database's AUTOINCREMENT. The row goes up on the next push and appears on
  /// the web as an ordinary expense, indistinguishable from one keyed in at
  /// the counter — because by then that is what it is.
  static Future<void> _recordExpense(Database local, CloudCommand c) async {
    await local.insert('expenses', {
      'description': c.string('description'),
      'category': c.string('category', 'general'),
      'amount': c.money('amount'),
      'operator': c.string('operator'),
      'at': c.string('at', DateTime.now().toIso8601String()),
    });
  }

  /// Where carried-out instructions are remembered.
  ///
  /// Delivery is at-least-once by design — the portal marks a command
  /// delivered only when the till says it has it, so a reply lost on the way
  /// back costs a repeat. For `resync` a repeat is free. For `record_expense`
  /// a repeat is a second expense in somebody's books, which nothing would
  /// ever flag. This table is what makes the repeat free for all of them.
  static const logTable = 'cloud_command_log';

  static Future<void> _ensureLog(Database local) async {
    await local.execute(
      'CREATE TABLE IF NOT EXISTS $logTable('
      'id INTEGER PRIMARY KEY, applied_at TEXT NOT NULL)',
    );
  }

  static Future<bool> alreadyApplied(Database local, int id) async {
    await _ensureLog(local);
    final rows = await local.query(
      logTable,
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  static Future<void> markApplied(Database local, int id) async {
    await _ensureLog(local);
    await local.insert(
      logTable,
      {'id': id, 'applied_at': DateTime.now().toIso8601String()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Carries out one instruction and records that it has been.
  ///
  /// Returns whether it may be acknowledged. `false` means the portal should
  /// send it again: either nothing here knows the name, or the handler threw.
  ///
  /// A command already in the log is acknowledged without being run again —
  /// that is the repeat case, and the right answer to it is a fresh
  /// acknowledgement, not a second expense.
  static Future<bool> apply(Database local, CloudCommand command) async {
    if (await alreadyApplied(local, command.id)) return true;

    final handler = _handlers[command.name];
    if (handler == null) return false;

    await handler(local, command);
    // After the handler, so a failure part-way leaves the command in the queue
    // to be tried again rather than marked done.
    await markApplied(local, command.id);
    return true;
  }
}
