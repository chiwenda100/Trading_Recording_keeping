import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_client_native.dart'
    if (dart.library.js_interop) 'api_client_web.dart' as platform;

const _defaultApiBaseUrl = kIsWeb
    ? 'http://localhost/trading_management_api/'
    : 'http://10.0.2.2/trading_management_api/';
const _apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: _defaultApiBaseUrl,
);

class ApiConfig {
  static final Uri _baseUri = Uri.parse(
    _apiBaseUrl.endsWith('/') ? _apiBaseUrl : '$_apiBaseUrl/',
  );

  static Uri endpoint(String filename) => _baseUri.resolve(filename);
}

class ApiHttpClient {
  ApiHttpClient._();

  static final http.Client shared = _createClient();

  static http.Client _createClient() {
    final client = platform.createClient();
    return kIsWeb ? client : NativeSessionClient(client);
  }
}

class NativeSessionClient extends http.BaseClient {
  NativeSessionClient(this._inner);

  final http.Client _inner;
  String? _sessionCookie;
  String? _sessionOrigin;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    request.headers['Origin'] = 'http://localhost';
    final origin = _originOf(request.url);
    if (_sessionCookie != null && origin == _sessionOrigin) {
      request.headers['Cookie'] = _sessionCookie!;
    }

    final response = await _inner.send(request);
    final setCookie = response.headers['set-cookie'];
    if (setCookie != null) {
      final cookie = setCookie.split(';').first.trim();
      final separator = cookie.indexOf('=');
      if (separator > 0) {
        final value = cookie.substring(separator + 1);
        _sessionCookie = value.isEmpty ? null : cookie;
        _sessionOrigin = value.isEmpty ? null : origin;
      }
    }
    return response;
  }

  @override
  void close() {
    _inner.close();
  }

  String _originOf(Uri uri) => '${uri.scheme}://${uri.host}:${uri.port}';
}
