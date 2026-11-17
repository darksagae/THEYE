import 'dart:async';
import 'dart:convert';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Epoch seconds, as Deriv sends them. Today's, so the day's cap counts them.
int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

/// Just enough of Deriv's API to trade five-minute contracts against.
class FakeDeriv {
  double balance = 1000;
  int virtualFlag = 1;
  bool currentApi = false;
  String loginId = 'VRTC100';
  DateTime now = DateTime.now().toUtc();
  List<double> closes = List.filled(210, 1.1);
  bool stale = false;
  bool loseBuyReply = false;
  void Function(Map<String, Object?>)? onRequest;
  double payoutFactor = 1.9;
  int bought = 0;
  int _next = 5000;

  final Map<int, Map<String, Object?>> _contracts = {};

  WebSocketChannel socket() => _FakeSocket(this);

  void expire(int id, {required bool won}) {
    final c = _contracts[id]!;
    final sell = won ? c['payout']! as double : 0.0;
    c
      ..['is_sold'] = 1
      ..['sell_price'] = sell
      ..['profit'] = sell - (c['buy_price']! as double)
      ..['sell_time'] = _now();
    balance += sell;
  }

  Map<String, Object?> answer(Map<String, Object?> m) {
    onRequest?.call(m);
    if (m.containsKey('ticks_history')) {
      final latest = DateTime.utc(
        now.year,
        now.month,
        now.day,
        now.hour,
        now.minute,
      ).subtract(const Duration(minutes: 1));
      if (m['style'] == 'candles') {
        return {
          'msg_type': 'candles',
          'candles': [
            for (var i = 0; i < closes.length; i++)
              {
                'epoch':
                    latest
                        .subtract(
                          Duration(
                            minutes: closes.length - 1 - i + (stale ? 3 : 0),
                          ),
                        )
                        .millisecondsSinceEpoch ~/
                    1000,
                'open': closes[i],
                'high': closes[i],
                'low': closes[i],
                'close': closes[i],
              },
          ],
        };
      }
      return {
        'msg_type': 'history',
        'history': {
          'prices': [closes.last],
          'times': [now.millisecondsSinceEpoch ~/ 1000],
        },
      };
    }
    if (m.containsKey('authorize')) {
      return {
        'msg_type': 'authorize',
        'authorize': {
          'loginid': loginId,
          'currency': 'USD',
          'balance': balance,
          'is_virtual': virtualFlag,
        },
      };
    }
    if (m.containsKey('active_symbols')) {
      return {
        'msg_type': 'active_symbols',
        'active_symbols': currentApi
            ? [
                {
                  'underlying_symbol': 'frxEURUSD',
                  'underlying_symbol_name': 'EUR/USD',
                  'pip_size': .0001,
                  'market': 'forex',
                },
              ]
            : <Object>[],
      };
    }
    if (m.containsKey('balance')) {
      return {
        'msg_type': 'balance',
        'balance': {'balance': balance, 'currency': 'USD'},
      };
    }
    if (m.containsKey('portfolio')) {
      return {
        'msg_type': 'portfolio',
        'portfolio': {
          'contracts': [
            for (final c in _contracts.values)
              if (c['is_sold'] == 0) c,
          ],
        },
      };
    }
    if (m.containsKey('proposal_open_contract')) {
      return {
        'msg_type': 'proposal_open_contract',
        'proposal_open_contract': _contracts[m['contract_id']] ?? {},
      };
    }
    if (m.containsKey('proposal')) {
      final stake = (m['amount']! as num).toDouble();
      return {
        'msg_type': 'proposal',
        'proposal': {
          'id': 'P${m['contract_type']}',
          'ask_price': stake,
          'payout': stake * payoutFactor,
          'contract_type': m['contract_type'],
          'underlying': m['symbol'],
        },
      };
    }
    if (m.containsKey('buy')) {
      final price = (m['price']! as num).toDouble();
      final id = _next++;
      bought++;
      balance -= price;
      _contracts[id] = {
        'contract_id': id,
        'contract_type': (m['buy']! as String).substring(1),
        'symbol': 'frxEURUSD',
        'underlying': 'frxEURUSD',
        'buy_price': price,
        'payout': price * payoutFactor,
        'date_start': _now(),
        'is_sold': 0,
      };
      return {
        'msg_type': 'buy',
        'buy': {
          'contract_id': id,
          'transaction_id': id + 1,
          'buy_price': price,
        },
      };
    }
    if (m.containsKey('sell')) {
      final c = _contracts[m['sell']]!;
      const soldFor = 6.0;
      c
        ..['is_sold'] = 1
        ..['sell_price'] = soldFor
        ..['profit'] = soldFor - (c['buy_price']! as double)
        ..['sell_time'] = _now();
      balance += soldFor;
      return {
        'msg_type': 'sell',
        'sell': {'sold_for': soldFor, 'transaction_id': 99},
      };
    }
    return {
      'msg_type': 'error',
      'error': {'code': 'UnknownCall', 'message': 'not faked: ${m.keys}'},
    };
  }
}

class _FakeSocket with StreamChannelMixin<dynamic> implements WebSocketChannel {
  _FakeSocket(this._deriv);

  final FakeDeriv _deriv;
  final _replies = StreamController<dynamic>();
  late final _sink = _FakeSink(this);

  @override
  Stream<dynamic> get stream => _replies.stream;

  @override
  WebSocketSink get sink => _sink;

  @override
  String? get protocol => null;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  Future<void> get ready => Future.value();

  void _receive(String raw) {
    final m = jsonDecode(raw) as Map<String, Object?>;
    final original = _deriv.answer(m);
    dynamic convert(dynamic value) {
      if (value is List) {
        return value.map(convert).toList();
      }
      if (value is Map) {
        return {
          for (final entry in value.entries)
            (entry.key == 'symbol' || entry.key == 'underlying'
                    ? 'underlying_symbol'
                    : entry.key):
                ([
                      'buy_price',
                      'sell_price',
                      'profit',
                      'ask_price',
                      'payout',
                      'sold_for',
                      'balance',
                    ].contains(entry.key) &&
                    entry.value is num
                ? '${entry.value}'
                : convert(entry.value)),
        };
      }
      return value;
    }

    final answer = _deriv.currentApi ? convert(original) as Map : original;
    if (m.containsKey('buy') && _deriv.loseBuyReply) {
      _replies.addError(StateError('Connection lost after buy'));
      return;
    }
    _replies.add(jsonEncode({...answer, 'req_id': m['req_id']}));
  }
}

class _FakeSink implements WebSocketSink {
  _FakeSink(this._socket);
  final _FakeSocket _socket;

  @override
  void add(dynamic data) => _socket._receive(data as String);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<dynamic> stream) => stream.forEach(add);

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    await _socket._replies.close();
  }

  @override
  Future<void> get done => _socket._replies.done;
}
