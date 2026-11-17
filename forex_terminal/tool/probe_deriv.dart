import 'dart:async';
import 'dart:convert';
import 'dart:io';

// Public read-only connectivity check. No token or trading request is used.
Future<void> main() async {
  WebSocket? socket;
  try {
    socket = await WebSocket.connect(
      'wss://api.derivws.com/trading/v1/options/ws/public',
    ).timeout(const Duration(seconds: 15));
    final messages = StreamIterator(
      socket.timeout(const Duration(seconds: 15)),
    );
    socket.add(jsonEncode({'ping': 1, 'req_id': 1}));
    while (await messages.moveNext()) {
      final reply = jsonDecode(messages.current as String) as Map;
      if (reply['req_id'] == 1) {
        stdout.writeln(
          jsonEncode({
            'endpoint': 'Deriv current public WebSocket',
            'connected': true,
            'ping': reply['ping'],
            'error': reply['error'],
            'orders_sent': 0,
          }),
        );
        break;
      }
    }
    await messages.cancel();
  } catch (e) {
    stdout.writeln(
      jsonEncode({
        'endpoint': 'Deriv current public WebSocket',
        'connected': false,
        'error_type': e.runtimeType.toString(),
        'orders_sent': 0,
      }),
    );
    exitCode = 1;
  } finally {
    await socket?.close();
  }
}
