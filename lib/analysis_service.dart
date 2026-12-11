import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import 'api_client.dart';
import 'local_database.dart';
import 'trading_service.dart';

class AnalysisRecord {
  const AnalysisRecord({
    required this.id,
    required this.tradeId,
    required this.asset,
    required this.tradeDate,
    required this.tradeType,
    required this.realizedPnl,
    required this.result,
    required this.higherDescription,
    required this.middleDescription,
    required this.lowerDescription,
    required this.createdAt,
  });

  final int id;
  final int tradeId;
  final String asset;
  final DateTime tradeDate;
  final String tradeType;
  final double realizedPnl;
  final String result;
  final String higherDescription;
  final String middleDescription;
  final String lowerDescription;
  final DateTime createdAt;

  factory AnalysisRecord.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final tradeId = json['trade_id'];
    final asset = json['asset'];
    final tradeType = json['trade_type'];
    final result = json['result'];
    final tradeDate = DateTime.tryParse('${json['trade_date']}');
    final createdAt = DateTime.tryParse('${json['created_at']}');
    final realizedPnl = double.tryParse('${json['realized_pnl']}');
    final higherDescription = json['higher_description'];
    final middleDescription = json['middle_description'];
    final lowerDescription = json['lower_description'];

    if (id is! int ||
        tradeId is! int ||
        asset is! String ||
        tradeType is! String ||
        result is! String ||
        tradeDate == null ||
        createdAt == null ||
        realizedPnl == null ||
        higherDescription is! String ||
        middleDescription is! String ||
        lowerDescription is! String) {
      throw const TradingException(
        'The server returned an invalid trading analysis.',
      );
    }

    return AnalysisRecord(
      id: id,
      tradeId: tradeId,
      asset: asset,
      tradeDate: tradeDate,
      tradeType: tradeType,
      realizedPnl: realizedPnl,
      result: result,
      higherDescription: higherDescription,
      middleDescription: middleDescription,
      lowerDescription: lowerDescription,
      createdAt: createdAt,
    );
  }
}

class AnalysisImageFile {
  const AnalysisImageFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

class AnalysisService {
  AnalysisService() : _client = ApiHttpClient.shared;

  static final Uri _endpoint = ApiConfig.endpoint('analysis.php');
  static final Uri _imageEndpoint = ApiConfig.endpoint('analysis-image.php');

  final http.Client _client;
  final _localDatabase = LocalDatabase.instance;

  bool get _useLocalStorage =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<List<AnalysisRecord>> loadAnalyses(int accountId) async {
    if (_useLocalStorage) {
      try {
        final database = await _localDatabase.database;
        final userId = await _localDatabase.currentUserId();
        final rows = await database.rawQuery(
          '''
          SELECT a.id, a.trade_id, a.higher_description, a.middle_description,
                 a.lower_description, a.created_at, t.asset, t.trade_date,
                 t.trade_type, t.realized_pnl
          FROM trading_analyses a
          JOIN trades t ON t.id = a.trade_id AND t.user_id = a.user_id
                       AND t.account_id = a.account_id
          WHERE a.user_id = ? AND a.account_id = ?
          ORDER BY a.created_at DESC, a.id DESC
          ''',
          [userId, accountId],
        );
        return rows.map(_analysisFromLocalRow).toList();
      } on LocalDatabaseException catch (error) {
        throw TradingException(error.message);
      } on DatabaseException catch (error) {
        throw TradingException('Unable to load trading analysis: $error');
      }
    }

    final response = await _requestJson(
      _endpoint.replace(
        queryParameters: {'action': 'list', 'account_id': '$accountId'},
      ),
    );
    final records = response['analyses'];
    if (records is! List<dynamic>) {
      throw const TradingException(
        'The server returned an invalid trading analysis list.',
      );
    }
    return records.map((record) {
      if (record is! Map<String, dynamic>) {
        throw const TradingException(
          'The server returned an invalid trading analysis.',
        );
      }
      return AnalysisRecord.fromJson(record);
    }).toList();
  }

  Future<AnalysisRecord> saveAnalysis({
    required int accountId,
    required int tradeId,
    required AnalysisImageFile higherImage,
    required String higherDescription,
    required AnalysisImageFile middleImage,
    required String middleDescription,
    required AnalysisImageFile lowerImage,
    required String lowerDescription,
  }) async {
    if (_useLocalStorage) {
      _validateLocalImage(higherImage, 'higher');
      _validateLocalImage(middleImage, 'middle');
      _validateLocalImage(lowerImage, 'lower');
      _validateDescription(higherDescription, 'Higher');
      _validateDescription(middleDescription, 'Middle');
      _validateDescription(lowerDescription, 'Lower');
      try {
        final database = await _localDatabase.database;
        final userId = await _localDatabase.currentUserId();
        final trade = await database.query(
          'trades',
          columns: const ['id'],
          where: 'id = ? AND account_id = ? AND user_id = ?',
          whereArgs: [tradeId, accountId, userId],
          limit: 1,
        );
        if (trade.isEmpty) {
          throw const TradingException(
            'That Asset Record trade was not found.',
          );
        }
        final createdAt = DateTime.now().toUtc().toIso8601String();
        final analysisId = await database.insert('trading_analyses', {
          'user_id': userId,
          'account_id': accountId,
          'trade_id': tradeId,
          'higher_image': higherImage.bytes,
          'higher_description': higherDescription.trim(),
          'middle_image': middleImage.bytes,
          'middle_description': middleDescription.trim(),
          'lower_image': lowerImage.bytes,
          'lower_description': lowerDescription.trim(),
          'created_at': createdAt,
        });
        final rows = await database.rawQuery(
          '''
          SELECT a.id, a.trade_id, a.higher_description, a.middle_description,
                 a.lower_description, a.created_at, t.asset, t.trade_date,
                 t.trade_type, t.realized_pnl
          FROM trading_analyses a
          JOIN trades t ON t.id = a.trade_id AND t.user_id = a.user_id
                       AND t.account_id = a.account_id
          WHERE a.user_id = ? AND a.account_id = ? AND a.id = ?
          LIMIT 1
          ''',
          [userId, accountId, analysisId],
        );
        if (rows.isEmpty) {
          throw const TradingException('Unable to read the saved analysis.');
        }
        return _analysisFromLocalRow(rows.first);
      } on LocalDatabaseException catch (error) {
        throw TradingException(error.message);
      } on DatabaseException catch (error) {
        throw TradingException('Unable to save trading analysis: $error');
      }
    }

    final request =
        http.MultipartRequest(
            'POST',
            _endpoint.replace(queryParameters: const {'action': 'create'}),
          )
          ..fields['account_id'] = '$accountId'
          ..fields['trade_id'] = '$tradeId'
          ..fields['higher_description'] = higherDescription
          ..fields['middle_description'] = middleDescription
          ..fields['lower_description'] = lowerDescription;

    for (final entry in <(String, AnalysisImageFile)>[
      ('higher', higherImage),
      ('middle', middleImage),
      ('lower', lowerImage),
    ]) {
      final (timeframe, file) = entry;
      final bytes = file.bytes;
      if (bytes.isEmpty) {
        throw TradingException(
          'Could not read the selected $timeframe timeframe image. Please choose it again.',
        );
      }
      if (bytes.length > 5 * 1024 * 1024) {
        throw TradingException('Each timeframe image must be 5 MB or smaller.');
      }
      request.files.add(
        http.MultipartFile.fromBytes(
          '${timeframe}_image',
          bytes,
          filename: file.name,
        ),
      );
    }

    late final http.Response response;
    try {
      response = await http.Response.fromStream(await _client.send(request));
    } on http.ClientException {
      throw const TradingException(
        'Could not reach the XAMPP API. Check that Apache is running.',
      );
    }
    final data = _decodeResponse(response);
    final record = data['analysis'];
    if (record is! Map<String, dynamic>) {
      throw const TradingException(
        'The server returned an invalid saved analysis.',
      );
    }
    return AnalysisRecord.fromJson(record);
  }

  Future<Uint8List> loadImage(int analysisId, String timeframe) async {
    if (!const {'higher', 'middle', 'lower'}.contains(timeframe)) {
      throw const TradingException('Invalid analysis timeframe.');
    }
    if (_useLocalStorage) {
      try {
        final database = await _localDatabase.database;
        final userId = await _localDatabase.currentUserId();
        final rows = await database.query(
          'trading_analyses',
          columns: ['${timeframe}_image'],
          where: 'id = ? AND user_id = ?',
          whereArgs: [analysisId, userId],
          limit: 1,
        );
        if (rows.isEmpty) {
          throw const TradingException('Could not load the analysis image.');
        }
        return rows.first['${timeframe}_image'] as Uint8List;
      } on LocalDatabaseException catch (error) {
        throw TradingException(error.message);
      } on DatabaseException catch (error) {
        throw TradingException('Could not load the analysis image: $error');
      }
    }

    final uri = _imageEndpoint.replace(
      queryParameters: {'id': '$analysisId', 'timeframe': timeframe},
    );

    late final http.Response response;
    try {
      response = await _client.get(uri);
    } on http.ClientException {
      throw const TradingException(
        'Could not load the analysis image. Check that Apache is running.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final data = _decodeJsonBody(response.body);
      final message = data['message'];
      throw TradingException(
        message is String ? message : 'Could not load the analysis image.',
      );
    }
    return response.bodyBytes;
  }

  AnalysisRecord _analysisFromLocalRow(Map<String, Object?> row) {
    final pnl = (row['realized_pnl'] as num).toDouble();
    return AnalysisRecord.fromJson({
      'id': row['id'],
      'trade_id': row['trade_id'],
      'asset': row['asset'],
      'trade_date': row['trade_date'],
      'trade_type': row['trade_type'],
      'realized_pnl': pnl,
      'result': pnl < 0 ? 'Loss' : (pnl > 0 ? 'Profit' : 'Breakeven'),
      'higher_description': row['higher_description'],
      'middle_description': row['middle_description'],
      'lower_description': row['lower_description'],
      'created_at': row['created_at'],
    });
  }

  void _validateLocalImage(AnalysisImageFile image, String timeframe) {
    if (image.bytes.isEmpty) {
      throw TradingException(
        'Could not read the selected $timeframe timeframe image. Please choose it again.',
      );
    }
    if (image.bytes.length > 5 * 1024 * 1024) {
      throw TradingException('Each timeframe image must be 5 MB or smaller.');
    }
  }

  void _validateDescription(String description, String timeframe) {
    final trimmed = description.trim();
    if (trimmed.isEmpty || trimmed.length > 5000) {
      throw TradingException(
        '$timeframe timeframe description is required and must be 5,000 characters or fewer.',
      );
    }
  }

  Future<Map<String, dynamic>> _requestJson(Uri uri) async {
    late final http.Response response;
    try {
      response = await _client.get(uri);
    } on http.ClientException {
      throw const TradingException(
        'Could not reach the XAMPP API. Check that Apache is running.',
      );
    }
    return _decodeResponse(response);
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    final data = _decodeJsonBody(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = data['message'];
      throw TradingException(
        message is String ? message : 'The request could not be completed.',
      );
    }
    return data;
  }

  Map<String, dynamic> _decodeJsonBody(String body) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const TradingException(
        'The XAMPP API returned an invalid response.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const TradingException(
        'The XAMPP API returned an invalid response.',
      );
    }
    return decoded;
  }
}
