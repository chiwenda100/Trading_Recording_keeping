import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:trading_management/api_client.dart';

void main() {
  test(
    'native requests send the PHP session cookie and permitted origin',
    () async {
      final delegate = _RecordingClient([
        {'set-cookie': 'TRADING_MANAGEMENT_SESSION=abc123; path=/; HttpOnly'},
        {'set-cookie': 'TRADING_MANAGEMENT_SESSION=; path=/; HttpOnly'},
        {},
      ]);
      final client = NativeSessionClient(delegate);
      final endpoint = Uri.parse(
        'http://10.0.2.2/trading_management_api/auth.php',
      );

      await client.send(http.Request('GET', endpoint));
      expect(delegate.requests[0].headers['Origin'], 'http://localhost');
      expect(delegate.requests[0].headers.containsKey('Cookie'), isFalse);

      await client.send(http.Request('GET', endpoint));
      expect(
        delegate.requests[1].headers['Cookie'],
        'TRADING_MANAGEMENT_SESSION=abc123',
      );

      await client.send(http.Request('GET', endpoint));
      expect(delegate.requests[2].headers.containsKey('Cookie'), isFalse);
      client.close();
    },
  );
}

class _RecordingClient extends http.BaseClient {
  _RecordingClient(this._responseHeaders);

  final List<Map<String, String>> _responseHeaders;
  final List<http.BaseRequest> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    return http.StreamedResponse(
      const Stream<List<int>>.empty(),
      200,
      headers: _responseHeaders.removeAt(0),
    );
  }
}
