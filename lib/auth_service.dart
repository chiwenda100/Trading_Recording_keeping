import 'dart:convert';

import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;

class AuthUser {
  const AuthUser({
    required this.id,
    required this.name,
    required this.email,
  });

  final int id;
  final String name;
  final String email;

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final email = json['email'];
    if (id is! int || name is! String || email is! String) {
      throw const AuthException('The server returned an invalid user record.');
    }
    return AuthUser(id: id, name: name, email: email);
  }
}

class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AuthService {
  AuthService()
      : _client = BrowserClient()..withCredentials = true;

  static final Uri _endpoint =
      Uri.parse('http://localhost/trading_management_api/auth.php');

  final http.Client _client;

  Future<AuthUser> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final data = await _request('POST', 'register', {
      'name': name,
      'email': email,
      'password': password,
    });
    return AuthUser.fromJson(_userFrom(data));
  }

  Future<AuthUser> login({
    required String email,
    required String password,
  }) async {
    final data = await _request('POST', 'login', {
      'email': email,
      'password': password,
    });
    return AuthUser.fromJson(_userFrom(data));
  }

  Future<AuthUser?> currentUser() async {
    final data = await _request('GET', 'me');
    if (data['authenticated'] != true) return null;
    return AuthUser.fromJson(_userFrom(data));
  }

  Future<void> logout() async {
    await _request('POST', 'logout');
  }

  Future<AuthUser> updateProfile({
    required String name,
    required String email,
  }) async {
    final data = await _request('POST', 'update-profile', {
      'name': name,
      'email': email,
    });
    return AuthUser.fromJson(_userFrom(data));
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _request('POST', 'change-password', {
      'current_password': currentPassword,
      'new_password': newPassword,
    });
  }

  Map<String, dynamic> _userFrom(Map<String, dynamic> data) {
    final user = data['user'];
    if (user is! Map<String, dynamic>) {
      throw const AuthException('The server returned an invalid user record.');
    }
    return user;
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String action, [
    Map<String, String>? body,
  ]) async {
    final uri = _endpoint.replace(queryParameters: {'action': action});
    late final http.Response response;
    try {
      if (method == 'GET') {
        response = await _client.get(uri);
      } else {
        response = await _client.post(
          uri,
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode(body ?? const <String, String>{}),
        );
      }
    } on http.ClientException {
      throw const AuthException(
        'Could not reach the XAMPP API. Check that Apache is running.',
      );
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const AuthException('The XAMPP API returned an invalid response.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const AuthException('The XAMPP API returned an invalid response.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded['message'];
      throw AuthException(
        message is String ? message : 'The request could not be completed.',
      );
    }
    return decoded;
  }
}
