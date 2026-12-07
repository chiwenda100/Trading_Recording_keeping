import 'dart:convert';
import 'dart:typed_data';

import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;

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
  AnalysisService() : _client = BrowserClient()..withCredentials = true;

  static final Uri _endpoint =
      Uri.parse('http://localhost/trading_management_api/analysis.php');
  static final Uri _imageEndpoint =
      Uri.parse('http://localhost/trading_management_api/analysis-image.php');

  final http.Client _client;

  Future<List<AnalysisRecord>> loadAnalyses(int accountId) async {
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
    final request = http.MultipartRequest(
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
        throw TradingException(
          'Each timeframe image must be 5 MB or smaller.',
        );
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
    final uri = _imageEndpoint.replace(
      queryParameters: {
        'id': '$analysisId',
        'timeframe': timeframe,
      },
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
      throw const TradingException('The XAMPP API returned an invalid response.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const TradingException('The XAMPP API returned an invalid response.');
    }
    return decoded;
  }
}
