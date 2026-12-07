import 'dart:convert';

import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;

import 'trading_service.dart';

class EdgeMetrics {
  const EdgeMetrics({
    required this.tradeCount,
    required this.wins,
    required this.losses,
    required this.breakeven,
    required this.netPnl,
    required this.expectancy,
    required this.winRate,
    required this.averageWin,
    required this.averageLoss,
    required this.profitFactor,
  });

  final int tradeCount;
  final int wins;
  final int losses;
  final int breakeven;
  final double netPnl;
  final double expectancy;
  final double winRate;
  final double averageWin;
  final double averageLoss;
  final double? profitFactor;

  factory EdgeMetrics.fromJson(Map<String, dynamic> json) {
    final tradeCount = json['trade_count'];
    final wins = json['wins'];
    final losses = json['losses'];
    final breakeven = json['breakeven'];
    final netPnl = _number(json['net_pnl']);
    final expectancy = _number(json['expectancy']);
    final winRate = _number(json['win_rate']);
    final averageWin = _number(json['average_win']);
    final averageLoss = _number(json['average_loss']);
    final rawProfitFactor = json['profit_factor'];
    if (tradeCount is! int ||
        wins is! int ||
        losses is! int ||
        breakeven is! int ||
        netPnl == null ||
        expectancy == null ||
        winRate == null ||
        averageWin == null ||
        averageLoss == null ||
        (rawProfitFactor != null && _number(rawProfitFactor) == null)) {
      throw const TradingException('The server returned invalid Edge metrics.');
    }

    return EdgeMetrics(
      tradeCount: tradeCount,
      wins: wins,
      losses: losses,
      breakeven: breakeven,
      netPnl: netPnl,
      expectancy: expectancy,
      winRate: winRate,
      averageWin: averageWin,
      averageLoss: averageLoss,
      profitFactor:
          rawProfitFactor == null ? null : _number(rawProfitFactor),
    );
  }
}

class MonthlyAmount {
  const MonthlyAmount({required this.period, required this.amount});

  final String period;
  final double amount;

  factory MonthlyAmount.fromJson(Map<String, dynamic> json) {
    final period = json['period'];
    final amount = _number(json['amount']);
    if (period is! String || amount == null) {
      throw const TradingException('The server returned invalid chart data.');
    }
    return MonthlyAmount(period: period, amount: amount);
  }
}

class ProgressPoint {
  const ProgressPoint({
    required this.period,
    required this.cumulativePnl,
  });

  final String period;
  final double cumulativePnl;

  factory ProgressPoint.fromJson(Map<String, dynamic> json) {
    final period = json['period'];
    final cumulativePnl = _number(json['cumulative_pnl']);
    if (period is! String || cumulativePnl == null) {
      throw const TradingException('The server returned invalid progress data.');
    }
    return ProgressPoint(period: period, cumulativePnl: cumulativePnl);
  }
}

class AssetPerformance {
  const AssetPerformance({
    required this.asset,
    required this.tradeCount,
    required this.netPnl,
  });

  final String asset;
  final int tradeCount;
  final double netPnl;

  factory AssetPerformance.fromJson(Map<String, dynamic> json) {
    final asset = json['asset'];
    final tradeCount = int.tryParse('${json['trade_count']}');
    final netPnl = _number(json['net_pnl']);
    if (asset is! String || tradeCount == null || netPnl == null) {
      throw const TradingException('The server returned invalid asset data.');
    }
    return AssetPerformance(
      asset: asset,
      tradeCount: tradeCount,
      netPnl: netPnl,
    );
  }
}

class CashMovement {
  const CashMovement({
    required this.type,
    required this.amount,
    required this.date,
    required this.note,
  });

  final String type;
  final double amount;
  final DateTime date;
  final String? note;

  factory CashMovement.fromJson(Map<String, dynamic> json) {
    final type = json['type'];
    final amount = _number(json['amount']);
    final date = DateTime.tryParse('${json['date']}');
    final note = json['note'];
    if (type is! String ||
        amount == null ||
        date == null ||
        (note != null && note is! String)) {
      throw const TradingException('The server returned invalid cash movement data.');
    }
    return CashMovement(
      type: type,
      amount: amount,
      date: date,
      note: note is String ? note : null,
    );
  }
}

class EdgeDashboard {
  const EdgeDashboard({
    required this.balance,
    required this.startingBalance,
    required this.totalDeposits,
    required this.totalWithdrawals,
    required this.metrics,
    required this.depositsByMonth,
    required this.withdrawalsByMonth,
    required this.assets,
    required this.progress,
    required this.cashMovements,
  });

  final double balance;
  final double startingBalance;
  final double totalDeposits;
  final double totalWithdrawals;
  final EdgeMetrics metrics;
  final List<MonthlyAmount> depositsByMonth;
  final List<MonthlyAmount> withdrawalsByMonth;
  final List<AssetPerformance> assets;
  final List<ProgressPoint> progress;
  final List<CashMovement> cashMovements;

  factory EdgeDashboard.fromJson(Map<String, dynamic> json) {
    final account = json['account'];
    final totals = json['totals'];
    final metrics = json['metrics'];
    if (account is! Map<String, dynamic> ||
        totals is! Map<String, dynamic> ||
        metrics is! Map<String, dynamic>) {
      throw const TradingException('The server returned an invalid Edge dashboard.');
    }
    final balance = _number(account['balance']);
    final startingBalance = _number(account['starting_balance']);
    final deposits = _number(totals['deposits']);
    final withdrawals = _number(totals['withdrawals']);
    if (balance == null ||
        startingBalance == null ||
        deposits == null ||
        withdrawals == null) {
      throw const TradingException('The server returned an invalid account summary.');
    }

    return EdgeDashboard(
      balance: balance,
      startingBalance: startingBalance,
      totalDeposits: deposits,
      totalWithdrawals: withdrawals,
      metrics: EdgeMetrics.fromJson(metrics),
      depositsByMonth: _parseList(
        json['deposits_by_month'],
        MonthlyAmount.fromJson,
      ),
      withdrawalsByMonth: _parseList(
        json['withdrawals_by_month'],
        MonthlyAmount.fromJson,
      ),
      assets: _parseList(json['assets'], AssetPerformance.fromJson),
      progress: _parseList(json['progress'], ProgressPoint.fromJson),
      cashMovements: _parseList(json['cash_flows'], CashMovement.fromJson),
    );
  }
}

class EdgeService {
  EdgeService() : _client = BrowserClient()..withCredentials = true;

  static final Uri _endpoint =
      Uri.parse('http://localhost/trading_management_api/edge.php');

  final http.Client _client;

  Future<EdgeDashboard> loadDashboard(int accountId) async {
    final response = await _send(
      _endpoint.replace(
        queryParameters: {'action': 'dashboard', 'account_id': '$accountId'},
      ),
    );
    return EdgeDashboard.fromJson(response);
  }

  Future<void> recordCashMovement({
    required int accountId,
    required String type,
    required String amount,
    required String date,
    required String note,
  }) async {
    final uri = _endpoint.replace(queryParameters: const {'action': 'cash-flow'});
    late final http.Response response;
    try {
      response = await _client.post(
        uri,
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({
          'account_id': accountId,
          'type': type,
          'amount': amount,
          'date': date,
          'note': note,
        }),
      );
    } on http.ClientException {
      throw const TradingException(
        'Could not reach the XAMPP API. Check that Apache is running.',
      );
    }
    _decodeResponse(response);
  }

  Future<Map<String, dynamic>> _send(Uri uri) async {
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
    final dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const TradingException('The XAMPP API returned an invalid response.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const TradingException('The XAMPP API returned an invalid response.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded['message'];
      throw TradingException(
        message is String ? message : 'The request could not be completed.',
      );
    }
    return decoded;
  }
}

double? _number(dynamic value) {
  if (value is num) return value.toDouble();
  return value is String ? double.tryParse(value) : null;
}

List<T> _parseList<T>(
  dynamic raw,
  T Function(Map<String, dynamic>) parse,
) {
  if (raw is! List<dynamic>) {
    throw const TradingException('The server returned invalid chart data.');
  }
  return raw.map((item) {
    if (item is! Map<String, dynamic>) {
      throw const TradingException('The server returned invalid chart data.');
    }
    return parse(item);
  }).toList();
}
