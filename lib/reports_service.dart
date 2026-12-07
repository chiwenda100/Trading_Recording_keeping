import 'dart:convert';

import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;

import 'trading_service.dart';

class ReportSummary {
  const ReportSummary({
    required this.tradeCount,
    required this.wins,
    required this.losses,
    required this.breakeven,
    required this.netPnl,
    required this.expectancy,
    required this.winRate,
  });

  final int tradeCount;
  final int wins;
  final int losses;
  final int breakeven;
  final double netPnl;
  final double expectancy;
  final double winRate;

  factory ReportSummary.fromJson(Map<String, dynamic> json) {
    final tradeCount = int.tryParse('${json['trade_count']}');
    final wins = int.tryParse('${json['wins']}');
    final losses = int.tryParse('${json['losses']}');
    final breakeven = int.tryParse('${json['breakeven']}');
    final netPnl = _number(json['net_pnl']);
    final expectancy = _number(json['expectancy']);
    final winRate = _number(json['win_rate']);
    if (tradeCount == null ||
        wins == null ||
        losses == null ||
        breakeven == null ||
        netPnl == null ||
        expectancy == null ||
        winRate == null) {
      throw const TradingException(
        'The server returned invalid report metrics.',
      );
    }
    return ReportSummary(
      tradeCount: tradeCount,
      wins: wins,
      losses: losses,
      breakeven: breakeven,
      netPnl: netPnl,
      expectancy: expectancy,
      winRate: winRate,
    );
  }
}

class ReportAsset {
  const ReportAsset({
    required this.asset,
    required this.tradeCount,
    required this.netPnl,
    required this.wins,
    required this.losses,
    required this.breakeven,
  });

  final String asset;
  final int tradeCount;
  final double netPnl;
  final int wins;
  final int losses;
  final int breakeven;

  factory ReportAsset.fromJson(Map<String, dynamic> json) {
    final asset = json['asset'];
    final tradeCount = int.tryParse('${json['trade_count']}');
    final netPnl = _number(json['net_pnl']);
    final wins = int.tryParse('${json['wins']}');
    final losses = int.tryParse('${json['losses']}');
    final breakeven = int.tryParse('${json['breakeven']}');
    if (asset is! String ||
        tradeCount == null ||
        netPnl == null ||
        wins == null ||
        losses == null ||
        breakeven == null) {
      throw const TradingException(
        'The server returned invalid report asset data.',
      );
    }
    return ReportAsset(
      asset: asset,
      tradeCount: tradeCount,
      netPnl: netPnl,
      wins: wins,
      losses: losses,
      breakeven: breakeven,
    );
  }
}

class ReportProgress {
  const ReportProgress({required this.period, required this.cumulativePnl});

  final String period;
  final double cumulativePnl;

  factory ReportProgress.fromJson(Map<String, dynamic> json) {
    final period = json['period'];
    final cumulativePnl = _number(json['cumulative_pnl']);
    if (period is! String || cumulativePnl == null) {
      throw const TradingException(
        'The server returned invalid report progress.',
      );
    }
    return ReportProgress(period: period, cumulativePnl: cumulativePnl);
  }
}

class TradingReport {
  const TradingReport({
    required this.accountName,
    required this.currency,
    required this.from,
    required this.to,
    required this.summary,
    required this.assets,
    required this.progress,
    required this.trades,
  });

  final String accountName;
  final String currency;
  final DateTime from;
  final DateTime to;
  final ReportSummary summary;
  final List<ReportAsset> assets;
  final List<ReportProgress> progress;
  final List<TradeRecord> trades;

  factory TradingReport.fromJson(Map<String, dynamic> json) {
    final account = json['account'];
    final range = json['range'];
    final summary = json['summary'];
    if (account is! Map<String, dynamic> ||
        range is! Map<String, dynamic> ||
        summary is! Map<String, dynamic> ||
        account['name'] is! String ||
        account['currency'] is! String) {
      throw const TradingException(
        'The server returned an invalid trading report.',
      );
    }
    final from = DateTime.tryParse('${range['from']}');
    final to = DateTime.tryParse('${range['to']}');
    if (from == null || to == null) {
      throw const TradingException(
        'The server returned an invalid report date range.',
      );
    }
    return TradingReport(
      accountName: account['name'] as String,
      currency: account['currency'] as String,
      from: from,
      to: to,
      summary: ReportSummary.fromJson(summary),
      assets: _parseList(json['assets'], ReportAsset.fromJson),
      progress: _parseList(json['progress'], ReportProgress.fromJson),
      trades: _parseList(json['trades'], TradeRecord.fromJson),
    );
  }
}

class ReportsService {
  ReportsService() : _client = BrowserClient()..withCredentials = true;

  static final Uri _endpoint = Uri.parse(
    'http://localhost/trading_management_api/reports.php',
  );

  final http.Client _client;

  Future<TradingReport> loadReport({
    required int accountId,
    required String from,
    required String to,
  }) async {
    final uri = _endpoint.replace(
      queryParameters: {
        'action': 'report',
        'account_id': '$accountId',
        'from': from,
        'to': to,
      },
    );
    late final http.Response response;
    try {
      response = await _client.get(uri);
    } on http.ClientException {
      throw const TradingException(
        'Could not reach the XAMPP API. Check that Apache is running.',
      );
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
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
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded['message'];
      throw TradingException(
        message is String ? message : 'The report could not be generated.',
      );
    }
    return TradingReport.fromJson(decoded);
  }
}

double? _number(dynamic value) {
  if (value is num) return value.toDouble();
  return value is String ? double.tryParse(value) : null;
}

List<T> _parseList<T>(dynamic raw, T Function(Map<String, dynamic>) parse) {
  if (raw is! List<dynamic>) {
    throw const TradingException('The server returned invalid report data.');
  }
  return raw.map((item) {
    if (item is! Map<String, dynamic>) {
      throw const TradingException('The server returned invalid report data.');
    }
    return parse(item);
  }).toList();
}
