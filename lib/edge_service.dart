import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import 'api_client.dart';
import 'local_database.dart';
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
      profitFactor: rawProfitFactor == null ? null : _number(rawProfitFactor),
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
  const ProgressPoint({required this.period, required this.cumulativePnl});

  final String period;
  final double cumulativePnl;

  factory ProgressPoint.fromJson(Map<String, dynamic> json) {
    final period = json['period'];
    final cumulativePnl = _number(json['cumulative_pnl']);
    if (period is! String || cumulativePnl == null) {
      throw const TradingException(
        'The server returned invalid progress data.',
      );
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
      throw const TradingException(
        'The server returned invalid cash movement data.',
      );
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
      throw const TradingException(
        'The server returned an invalid Edge dashboard.',
      );
    }
    final balance = _number(account['balance']);
    final startingBalance = _number(account['starting_balance']);
    final deposits = _number(totals['deposits']);
    final withdrawals = _number(totals['withdrawals']);
    if (balance == null ||
        startingBalance == null ||
        deposits == null ||
        withdrawals == null) {
      throw const TradingException(
        'The server returned an invalid account summary.',
      );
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
  EdgeService() : _client = ApiHttpClient.shared;

  static final Uri _endpoint = ApiConfig.endpoint('edge.php');

  final http.Client _client;
  final _localDatabase = LocalDatabase.instance;

  bool get _useLocalStorage =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<EdgeDashboard> loadDashboard(int accountId) async {
    if (_useLocalStorage) {
      try {
        final database = await _localDatabase.database;
        final userId = await _localDatabase.currentUserId();
        return await _loadLocalDashboard(database, userId, accountId);
      } on LocalDatabaseException catch (error) {
        throw TradingException(error.message);
      } on DatabaseException catch (error) {
        throw TradingException('Unable to load trading progress: $error');
      }
    }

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
    if (_useLocalStorage) {
      try {
        final amountValue = double.tryParse(amount);
        final movementDate = DateTime.tryParse(date);
        if (amountValue == null ||
            !amountValue.isFinite ||
            amountValue <= 0 ||
            movementDate == null ||
            !const {'Deposit', 'Withdrawal'}.contains(type)) {
          throw const TradingException('Enter valid cash movement details.');
        }
        final database = await _localDatabase.database;
        final userId = await _localDatabase.currentUserId();
        final accounts = await database.query(
          'trading_accounts',
          columns: const ['id'],
          where: 'id = ? AND user_id = ?',
          whereArgs: [accountId, userId],
          limit: 1,
        );
        if (accounts.isEmpty) {
          throw const TradingException(
            'The selected trading account was not found.',
          );
        }
        await database.insert('cash_movements', {
          'user_id': userId,
          'account_id': accountId,
          'movement_type': type,
          'amount': amountValue,
          'movement_date': _dateOnly(movementDate),
          'note': note.trim().isEmpty ? null : note.trim(),
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });
        return;
      } on LocalDatabaseException catch (error) {
        throw TradingException(error.message);
      } on DatabaseException catch (error) {
        throw TradingException('Unable to record the cash movement: $error');
      }
    }

    final uri = _endpoint.replace(
      queryParameters: const {'action': 'cash-flow'},
    );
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

  Future<EdgeDashboard> _loadLocalDashboard(
    Database database,
    int userId,
    int accountId,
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
    final account = accounts.first;
    final trades = await database.query(
      'trades',
      where: 'account_id = ? AND user_id = ?',
      whereArgs: [accountId, userId],
    );
    final movements = await database.query(
      'cash_movements',
      where: 'account_id = ? AND user_id = ?',
      whereArgs: [accountId, userId],
      orderBy: 'movement_date DESC, id DESC',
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
    final winAmount = trades.fold<double>(0, (total, trade) {
      final pnl = (trade['realized_pnl'] as num).toDouble();
      return total + (pnl > 0 ? pnl : 0);
    });
    final lossAmount = trades.fold<double>(0, (total, trade) {
      final pnl = (trade['realized_pnl'] as num).toDouble();
      return total + (pnl < 0 ? -pnl : 0);
    });
    final startingBalance = (account['starting_balance'] as num).toDouble();
    var deposits = startingBalance;
    var withdrawals = 0.0;
    final depositsByMonth = <String, double>{};
    final withdrawalsByMonth = <String, double>{};
    final createdAt = DateTime.tryParse(account['created_at'] as String);
    final openingMonth = createdAt == null
        ? DateTime.now().toIso8601String().substring(0, 7)
        : _monthForDate(createdAt);
    depositsByMonth[openingMonth] = startingBalance;
    final cashFlows = <Map<String, Object?>>[];
    for (final movement in movements) {
      final type = movement['movement_type'] as String;
      final amount = (movement['amount'] as num).toDouble();
      final date = movement['movement_date'] as String;
      final month = date.substring(0, 7);
      if (type == 'Deposit') {
        deposits += amount;
        depositsByMonth.update(
          month,
          (total) => total + amount,
          ifAbsent: () => amount,
        );
      } else {
        withdrawals += amount;
        withdrawalsByMonth.update(
          month,
          (total) => total + amount,
          ifAbsent: () => amount,
        );
      }
      cashFlows.add({
        'id': movement['id'],
        'type': type,
        'amount': amount,
        'date': date,
        'note': movement['note'],
      });
    }
    cashFlows.add({
      'id': null,
      'type': 'Opening deposit',
      'amount': startingBalance,
      'date': (account['created_at'] as String).substring(0, 10),
      'note': 'Starting balance',
    });

    final assetsByName = <String, List<Map<String, Object?>>>{};
    final pnlByMonth = <String, double>{};
    for (final trade in trades) {
      final asset = trade['asset'] as String;
      (assetsByName[asset] ??= []).add(trade);
      final month = (trade['trade_date'] as String).substring(0, 7);
      pnlByMonth.update(
        month,
        (total) => total + (trade['realized_pnl'] as num).toDouble(),
        ifAbsent: () => (trade['realized_pnl'] as num).toDouble(),
      );
    }
    final assets =
        assetsByName.entries.map((entry) {
          return {
            'asset': entry.key,
            'trade_count': entry.value.length,
            'net_pnl': entry.value.fold<double>(
              0,
              (total, trade) =>
                  total + (trade['realized_pnl'] as num).toDouble(),
            ),
          };
        }).toList()..sort((left, right) {
          final count = (right['trade_count'] as int).compareTo(
            left['trade_count'] as int,
          );
          return count == 0
              ? (left['asset'] as String).compareTo(right['asset'] as String)
              : count;
        });
    final months = pnlByMonth.keys.toList()..sort();
    var cumulativePnl = 0.0;
    final progress = months.map((month) {
      cumulativePnl += pnlByMonth[month]!;
      return {'period': month, 'cumulative_pnl': cumulativePnl};
    }).toList();

    return EdgeDashboard.fromJson({
      'account': {
        'balance': netPnl + deposits - withdrawals,
        'starting_balance': startingBalance,
      },
      'totals': {'deposits': deposits, 'withdrawals': withdrawals},
      'metrics': {
        'trade_count': trades.length,
        'wins': wins,
        'losses': losses,
        'breakeven': breakeven,
        'net_pnl': netPnl,
        'expectancy': trades.isEmpty ? 0 : netPnl / trades.length,
        'win_rate': wins + losses == 0 ? 0 : wins * 100 / (wins + losses),
        'average_win': wins == 0 ? 0 : winAmount / wins,
        'average_loss': losses == 0 ? 0 : lossAmount / losses,
        'profit_factor': lossAmount == 0 ? null : winAmount / lossAmount,
      },
      'deposits_by_month': _monthlyAmounts(depositsByMonth),
      'withdrawals_by_month': _monthlyAmounts(withdrawalsByMonth),
      'assets': assets,
      'progress': progress,
      'cash_flows': cashFlows,
    });
  }

  List<Map<String, Object?>> _monthlyAmounts(Map<String, double> amounts) {
    final periods = amounts.keys.toList()..sort();
    return periods
        .map((period) => {'period': period, 'amount': amounts[period]!})
        .toList();
  }

  String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  String _monthForDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}';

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

List<T> _parseList<T>(dynamic raw, T Function(Map<String, dynamic>) parse) {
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
