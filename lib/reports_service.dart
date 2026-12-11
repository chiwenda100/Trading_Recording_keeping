import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import 'api_client.dart';
import 'local_database.dart';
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
  ReportsService() : _client = ApiHttpClient.shared;

  static final Uri _endpoint = ApiConfig.endpoint('reports.php');

  final http.Client _client;
  final _localDatabase = LocalDatabase.instance;

  bool get _useLocalStorage =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<TradingReport> loadReport({
    required int accountId,
    required String from,
    required String to,
  }) async {
    if (_useLocalStorage) {
      try {
        final database = await _localDatabase.database;
        final userId = await _localDatabase.currentUserId();
        return await _loadLocalReport(database, userId, accountId, from, to);
      } on LocalDatabaseException catch (error) {
        throw TradingException(error.message);
      } on DatabaseException catch (error) {
        throw TradingException('Unable to generate the report: $error');
      }
    }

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

  Future<TradingReport> _loadLocalReport(
    Database database,
    int userId,
    int accountId,
    String from,
    String to,
  ) async {
    final accounts = await database.query(
      'trading_accounts',
      where: 'id = ? AND user_id = ?',
      whereArgs: [accountId, userId],
      limit: 1,
    );
    if (accounts.isEmpty) {
      throw const TradingException(
        'The selected trading account was not found.',
      );
    }
    final fromDate = DateTime.tryParse(from);
    final toDate = DateTime.tryParse(to);
    if (fromDate == null || toDate == null || from.compareTo(to) > 0) {
      throw const TradingException('Choose a valid report date range.');
    }
    final trades = await database.query(
      'trades',
      where: 'account_id = ? AND user_id = ? AND trade_date BETWEEN ? AND ?',
      whereArgs: [accountId, userId, from, to],
      orderBy: 'trade_date, id',
    );
    final wins = trades
        .where((trade) => (trade['realized_pnl'] as num) > 0)
        .length;
    final losses = trades
        .where((trade) => (trade['realized_pnl'] as num) < 0)
        .length;
    final breakeven = trades.length - wins - losses;
    final netPnl = trades.fold<double>(
      0,
      (total, trade) => total + (trade['realized_pnl'] as num).toDouble(),
    );
    final assetGroups = <String, List<Map<String, Object?>>>{};
    final monthlyTotals = <String, double>{};
    for (final trade in trades) {
      final asset = trade['asset'] as String;
      (assetGroups[asset] ??= []).add(trade);
      final month = (trade['trade_date'] as String).substring(0, 7);
      monthlyTotals.update(
        month,
        (total) => total + (trade['realized_pnl'] as num).toDouble(),
        ifAbsent: () => (trade['realized_pnl'] as num).toDouble(),
      );
    }
    final assets =
        assetGroups.entries.map((entry) {
          final values = entry.value;
          final assetWins = values
              .where((trade) => (trade['realized_pnl'] as num) > 0)
              .length;
          final assetLosses = values
              .where((trade) => (trade['realized_pnl'] as num) < 0)
              .length;
          return {
            'asset': entry.key,
            'trade_count': values.length,
            'net_pnl': values.fold<double>(
              0,
              (total, trade) =>
                  total + (trade['realized_pnl'] as num).toDouble(),
            ),
            'wins': assetWins,
            'losses': assetLosses,
            'breakeven': values.length - assetWins - assetLosses,
          };
        }).toList()..sort((left, right) {
          final count = (right['trade_count'] as int).compareTo(
            left['trade_count'] as int,
          );
          return count == 0
              ? (left['asset'] as String).compareTo(right['asset'] as String)
              : count;
        });

    var cumulativePnl = 0.0;
    final progress = monthlyTotals.keys.toList()..sort();
    final progressRows = progress.map((period) {
      cumulativePnl += monthlyTotals[period]!;
      return {'period': period, 'cumulative_pnl': cumulativePnl};
    }).toList();
    final account = accounts.first;
    return TradingReport.fromJson({
      'account': {
        'name': account['account_name'],
        'currency': account['currency'],
      },
      'range': {'from': from, 'to': to},
      'summary': {
        'trade_count': trades.length,
        'wins': wins,
        'losses': losses,
        'breakeven': breakeven,
        'net_pnl': netPnl,
        'expectancy': trades.isEmpty ? 0 : netPnl / trades.length,
        'win_rate': wins + losses == 0 ? 0 : wins * 100 / (wins + losses),
      },
      'assets': assets,
      'progress': progressRows,
      'trades': trades.map(_tradeJson).toList(),
    });
  }

  Map<String, Object?> _tradeJson(Map<String, Object?> trade) => {
    'id': trade['id'],
    'asset': trade['asset'],
    'trade_date': trade['trade_date'],
    'trade_type': trade['trade_type'],
    'volume': trade['volume'],
    'entry_price': trade['entry_price'],
    'stop_loss_price': trade['stop_loss_price'],
    'take_profit_price': trade['take_profit_price'],
    'realized_pnl': trade['realized_pnl'],
  };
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
