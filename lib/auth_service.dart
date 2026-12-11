import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import 'api_client.dart';
import 'local_database.dart';

class AuthUser {
  const AuthUser({required this.id, required this.name, required this.email});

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
  AuthService() : _client = ApiHttpClient.shared;

  static final Uri _endpoint = ApiConfig.endpoint('auth.php');
  static final _passwordAlgorithm = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 120000,
    bits: 256,
  );

  final http.Client _client;
  final _localDatabase = LocalDatabase.instance;

  bool get _useLocalStorage =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<AuthUser> register({
    required String name,
    required String email,
    required String password,
  }) async {
    if (_useLocalStorage) {
      final normalizedEmail = email.trim().toLowerCase();
      if (name.trim().isEmpty ||
          name.trim().length > 100 ||
          !_validEmail(normalizedEmail) ||
          password.length < 8) {
        throw const AuthException(
          'Enter a name, valid email, and password of at least 8 characters.',
        );
      }

      final salt = List<int>.generate(16, (_) => Random.secure().nextInt(256));
      final passwordHash = await _hashPassword(password, salt);
      final database = await _localDatabase.database;
      try {
        final userId = await database.transaction((transaction) async {
          final id = await transaction.insert('local_users', {
            'name': name.trim(),
            'email': normalizedEmail,
            'password_salt': base64Encode(salt),
            'password_hash': base64Encode(passwordHash),
          });
          await _localDatabase.setCurrentUserId(transaction, id);
          return id;
        });
        return AuthUser(id: userId, name: name.trim(), email: normalizedEmail);
      } on DatabaseException catch (error) {
        if (error.toString().contains('UNIQUE constraint failed')) {
          throw const AuthException(
            'An account with this email already exists.',
          );
        }
        throw AuthException('Unable to create the local account: $error');
      }
    }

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
    if (_useLocalStorage) {
      final database = await _localDatabase.database;
      final records = await database.query(
        'local_users',
        where: 'email = ?',
        whereArgs: [email.trim().toLowerCase()],
        limit: 1,
      );
      if (records.isEmpty) {
        throw const AuthException('Email or password is incorrect.');
      }
      final record = records.first;
      final salt = base64Decode(record['password_salt'] as String);
      final storedHash = base64Decode(record['password_hash'] as String);
      final providedHash = await _hashPassword(password, salt);
      if (!_constantTimeEquals(storedHash, providedHash)) {
        throw const AuthException('Email or password is incorrect.');
      }
      final userId = record['id'] as int;
      await _localDatabase.setCurrentUserId(database, userId);
      return AuthUser(
        id: userId,
        name: record['name'] as String,
        email: record['email'] as String,
      );
    }

    final data = await _request('POST', 'login', {
      'email': email,
      'password': password,
    });
    return AuthUser.fromJson(_userFrom(data));
  }

  Future<AuthUser?> currentUser() async {
    if (_useLocalStorage) {
      final database = await _localDatabase.database;
      final sessions = await database.query(
        'app_settings',
        columns: const ['value'],
        where: 'key = ?',
        whereArgs: const ['current_user_id'],
        limit: 1,
      );
      if (sessions.isEmpty) return null;
      final userId = int.tryParse(sessions.first['value'] as String);
      if (userId == null) {
        await _localDatabase.clearCurrentUser(database);
        throw const AuthException('The saved local session is invalid.');
      }
      final users = await database.query(
        'local_users',
        where: 'id = ?',
        whereArgs: [userId],
        limit: 1,
      );
      if (users.isEmpty) {
        await _localDatabase.clearCurrentUser(database);
        return null;
      }
      final user = users.first;
      return AuthUser(
        id: userId,
        name: user['name'] as String,
        email: user['email'] as String,
      );
    }

    final data = await _request('GET', 'me');
    if (data['authenticated'] != true) return null;
    return AuthUser.fromJson(_userFrom(data));
  }

  Future<void> logout() async {
    if (_useLocalStorage) {
      final database = await _localDatabase.database;
      await _localDatabase.clearCurrentUser(database);
      return;
    }
    await _request('POST', 'logout');
  }

  Future<AuthUser> updateProfile({
    required String name,
    required String email,
  }) async {
    if (_useLocalStorage) {
      final normalizedEmail = email.trim().toLowerCase();
      if (name.trim().isEmpty ||
          name.trim().length > 100 ||
          !_validEmail(normalizedEmail)) {
        throw const AuthException('Enter a valid name and email address.');
      }
      final database = await _localDatabase.database;
      final userId = await _localDatabase.currentUserId();
      try {
        await database.update(
          'local_users',
          {'name': name.trim(), 'email': normalizedEmail},
          where: 'id = ?',
          whereArgs: [userId],
        );
      } on DatabaseException catch (error) {
        if (error.toString().contains('UNIQUE constraint failed')) {
          throw const AuthException(
            'An account with this email already exists.',
          );
        }
        throw AuthException('Unable to update the local profile: $error');
      }
      return AuthUser(id: userId, name: name.trim(), email: normalizedEmail);
    }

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
    if (_useLocalStorage) {
      if (newPassword.length < 8) {
        throw const AuthException(
          'Use a new password of at least 8 characters.',
        );
      }
      final database = await _localDatabase.database;
      final userId = await _localDatabase.currentUserId();
      final users = await database.query(
        'local_users',
        where: 'id = ?',
        whereArgs: [userId],
        limit: 1,
      );
      if (users.isEmpty) {
        throw const AuthException('The local account could not be found.');
      }
      final user = users.first;
      final salt = base64Decode(user['password_salt'] as String);
      final storedHash = base64Decode(user['password_hash'] as String);
      final currentHash = await _hashPassword(currentPassword, salt);
      if (!_constantTimeEquals(storedHash, currentHash)) {
        throw const AuthException('Your current password is incorrect.');
      }
      final newSalt = List<int>.generate(
        16,
        (_) => Random.secure().nextInt(256),
      );
      await database.update(
        'local_users',
        {
          'password_salt': base64Encode(newSalt),
          'password_hash': base64Encode(
            await _hashPassword(newPassword, newSalt),
          ),
        },
        where: 'id = ?',
        whereArgs: [userId],
      );
      return;
    }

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

  Future<List<int>> _hashPassword(String password, List<int> salt) async {
    final key = await _passwordAlgorithm.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
    return key.extractBytes();
  }

  bool _constantTimeEquals(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < left.length; index++) {
      difference |= left[index] ^ right[index];
    }
    return difference == 0;
  }

  bool _validEmail(String email) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
}
