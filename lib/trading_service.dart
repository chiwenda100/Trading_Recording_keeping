import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import 'api_client.dart';
import 'local_database.dart';

class TradingException implements Exception {
  const TradingException(this.message);

  final String message;

  @override
  String toString() => message;
}

class TradingAccount {
  const TradingAccount({
    required this.id,
    required this.name,
    required this.startingBalance,
    required this.balance,
    required this.currency,
    required this.trades,
  });

  final int id;
  final String name;
  final double startingBalance;
  final double balance;
  final String currency;
  final List<TradeRecord> trades;

  factory TradingAccount.fromJson(Map<String, dynamic> json) {
    final account = json['account'];
    final rawTrades = json['trades'];
    if (account is! Map<String, dynamic> || rawTrades is! List<dynamic>) {
      throw const TradingException('The server returned an invalid account.');
    }

    final id = account['id'];
    final name = account['name'];
    final startingBalance = double.tryParse('${account['starting_balance']}');
    final balance = double.tryParse('${account['balance']}');
    final currency = account['currency'];
    if (id is! int ||
        name is! String ||
        startingBalance == null ||
        balance == null ||
        currency is! String) {
      throw const TradingException('The server returned an invalid account.');
    }

    return TradingAccount(
      id: id,
      name: name,
      startingBalance: startingBalance,
      balance: balance,
      currency: currency,
      trades: rawTrades.map((trade) {
        if (trade is! Map<String, dynamic>) {
          throw const TradingException('The server returned an invalid trade.');
        }
        return TradeRecord.fromJson(trade);
      }).toList(),
    );
  }
}

class TradingAccountSummary {
  const TradingAccountSummary({
    required this.id,
    required this.name,
    required this.currency,
    required this.startingBalance,
  });

  final int id;
  final String name;
  final String currency;
  final double startingBalance;

  factory TradingAccountSummary.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final currency = json['currency'];
    final startingBalance = double.tryParse('${json['starting_balance']}');
    if (id is! int ||
        name is! String ||
        currency is! String ||
        startingBalance == null) {
      throw const TradingException(
        'The server returned an invalid account list.',
      );
    }
    return TradingAccountSummary(
      id: id,
      name: name,
      currency: currency,
      startingBalance: startingBalance,
    );
  }
}

class TradeRecord {
  const TradeRecord({
    required this.id,
    required this.asset,
    required this.date,
    required this.type,
    required this.volume,
    required this.entryPrice,
    required this.stopLossPrice,
    required this.takeProfitPrice,
    required this.realizedPnl,
  });

  final int id;
  final String asset;
  final DateTime date;
  final String type;
  final double volume;
  final double entryPrice;
  final double stopLossPrice;
  final double takeProfitPrice;
  final double realizedPnl;

  factory TradeRecord.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final asset = json['asset'];
    final type = json['trade_type'];
    final date = DateTime.tryParse('${json['trade_date']}');
    final volume = double.tryParse('${json['volume']}');
    final entryPrice = double.tryParse('${json['entry_price']}');
    final stopLoss = double.tryParse('${json['stop_loss_price']}');
    final takeProfit = double.tryParse('${json['take_profit_price']}');
    final pnl = double.tryParse('${json['realized_pnl']}');

    if (id is! int ||
        asset is! String ||
        type is! String ||
        date == null ||
        volume == null ||
        entryPrice == null ||
        stopLoss == null ||
        takeProfit == null ||
        pnl == null) {
      throw const TradingException('The server returned an invalid trade.');
    }

    return TradeRecord(
      id: id,
      asset: asset,
      date: date,
      type: type,
      volume: volume,
      entryPrice: entryPrice,
      stopLossPrice: stopLoss,
      takeProfitPrice: takeProfit,
      realizedPnl: pnl,
    );
  }
}

class TradingService {
  TradingService() : _client = ApiHttpClient.shared;

  static final Uri _endpoint = ApiConfig.endpoint('trade.php');
  static final Uri _accountsEndpoint = ApiConfig.endpoint('accounts.php');

  final http.Client _client;
  final _localDatabase = LocalDatabase.instance;

  bool get _useLocalStorage =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<List<TradingAccountSummary>> loadAccounts() async {
    if (_useLocalStorage) {
      return _withLocalDatabase('Unable to load trading accounts', (
        database,
        userId,
      ) async {
        final rows = await database.query(
          'trading_accounts',
          where: 'user_id = ?',
          whereArgs: [userId],
          orderBy: 'id',
        );
        return rows
            .map(
              (row) => TradingAccountSummary(
                id: row['id'] as int,
                name: row['account_name'] as String,
                currency: row['currency'] as String,
                startingBalance: (row['starting_balance'] as num).toDouble(),
              ),
            )
            .toList();
      });
    }

    final data = await _request(_accountsEndpoint, 'GET', 'list');
    final accounts = data['accounts'];
    if (accounts is! List<dynamic>) {
      throw const TradingException(
        'The server returned an invalid account list.',
      );
    }
    return accounts.map((account) {
      if (account is! Map<String, dynamic>) {
        throw const TradingException('The server returned an invalid account.');
      }
      return TradingAccountSummary.fromJson(account);
    }).toList();
  }

  Future<TradingAccountSummary> createAccount({
    required String name,
    required String startingBalance,
  }) async {
    if (_useLocalStorage) {
      return _withLocalDatabase('Unable to create the trading account', (
        database,
        userId,
      ) async {
        final balance = double.tryParse(startingBalance);
        if (name.trim().isEmpty || balance == null || !balance.isFinite) {
          throw const TradingException(
            'Enter a valid account name and balance.',
          );
        }
        try {
          final id = await database.insert('trading_accounts', {
            'user_id': userId,
            'account_name': name.trim(),
            'currency': 'USD',
            'starting_balance': balance,
            'created_at': DateTime.now().toUtc().toIso8601String(),
          });
          return TradingAccountSummary(
            id: id,
            name: name.trim(),
            currency: 'USD',
            startingBalance: balance,
          );
        } on DatabaseException catch (error) {
          if (error.toString().contains('UNIQUE constraint failed')) {
            throw const TradingException(
              'An account with this name already exists.',
            );
          }
          rethrow;
        }
      });
    }

    final data = await _request(
      _accountsEndpoint,
      'POST',
      'create',
      body: {'name': name, 'starting_balance': startingBalance},
    );
    final account = data['account'];
    if (account is! Map<String, dynamic>) {
      throw const TradingException('The server returned an invalid account.');
    }
    return TradingAccountSummary.fromJson(account);
  }

  Future<TradingAccount> loadAccount(int accountId) async {
    if (_useLocalStorage) {
      return _withLocalDatabase('Unable to load the trading account', (
        database,
        userId,
      ) async {
        return _loadLocalAccount(database, userId, accountId);
      });
    }

    final data = await _request(
      _endpoint,
      'GET',
      'account',
      query: {'account_id': '$accountId'},
    );
    return TradingAccount.fromJson(data);
  }

  Future<TradingAccount> addTrade({
    required int accountId,
    required String asset,
    required String date,
    required String type,
    required String volume,
    required String entryPrice,
    required String stopLossPrice,
    required String takeProfitPrice,
    required String realizedPnl,
  }) async {
    if (_useLocalStorage) {
      return _withLocalDatabase('Unable to save the trade', (
        database,
        userId,
      ) async {
        final account = await database.query(
          'trading_accounts',
          columns: const ['id'],
          where: 'id = ? AND user_id = ?',
          whereArgs: [accountId, userId],
          limit: 1,
        );
        if (account.isEmpty) {
          throw const TradingException(
            'The selected trading account was not found.',
          );
        }
        final numbers = [
          volume,
          entryPrice,
          stopLossPrice,
          takeProfitPrice,
          realizedPnl,
        ].map(double.tryParse).toList();
        if (numbers.any((number) => number == null || !number.isFinite)) {
          throw const TradingException('Enter valid numbers for the trade.');
        }
        final tradeDate = DateTime.tryParse(date);
        if (tradeDate == null) {
          throw const TradingException('Enter a valid trade date.');
        }
        await database.insert('trades', {
          'user_id': userId,
          'account_id': accountId,
          'asset': asset.trim(),
          'trade_date': _dateOnly(tradeDate),
          'trade_type': type,
          'volume': numbers[0],
          'entry_price': numbers[1],
          'stop_loss_price': numbers[2],
          'take_profit_price': numbers[3],
          'realized_pnl': numbers[4],
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });
        return _loadLocalAccount(database, userId, accountId);
      });
    }

    final data = await _request(
      _endpoint,
      'POST',
      'trades',
      body: {
        'account_id': '$accountId',
        'asset': asset,
        'trade_date': date,
        'trade_type': type,
        'volume': volume,
        'entry_price': entryPrice,
        'stop_loss_price': stopLossPrice,
        'take_profit_price': takeProfitPrice,
        'realized_pnl': realizedPnl,
      },
    );
    return TradingAccount.fromJson(data);
  }

  Future<Map<String, dynamic>> _request(
    Uri endpoint,
    String method,
    String action, {
    Map<String, String>? body,
    Map<String, String>? query,
  }) async {
    final uri = endpoint.replace(
      queryParameters: {'action': action, ...?query},
    );
    late final http.Response response;
    try {
      response = method == 'GET'
          ? await _client.get(uri)
          : await _client.post(
              uri,
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode(body ?? const <String, String>{}),
            );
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
        message is String ? message : 'The request could not be completed.',
      );
    }
    return decoded;
  }

  Future<TradingAccount> _loadLocalAccount(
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
      orderBy: 'trade_date DESC, id DESC',
    );
    final movements = await database.query(
      'cash_movements',
      where: 'account_id = ? AND user_id = ?',
      whereArgs: [accountId, userId],
    );
    final startingBalance = (account['starting_balance'] as num).toDouble();
    final realizedPnl = trades.fold<double>(
      0,
      (total, trade) => total + (trade['realized_pnl'] as num).toDouble(),
    );
    final cashTotal = movements.fold<double>(0, (total, movement) {
      final amount = (movement['amount'] as num).toDouble();
      return total +
          (movement['movement_type'] == 'Deposit' ? amount : -amount);
    });
    return TradingAccount.fromJson({
      'account': {
        'id': accountId,
        'name': account['account_name'],
        'starting_balance': startingBalance,
        'balance': startingBalance + realizedPnl + cashTotal,
        'currency': account['currency'],
      },
      'trades': trades.map((trade) {
        return {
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
      }).toList(),
    });
  }

  Future<T> _withLocalDatabase<T>(
    String failureMessage,
    Future<T> Function(Database, int) operation,
  ) async {
    try {
      final database = await _localDatabase.database;
      final userId = await _localDatabase.currentUserId();
      return await operation(database, userId);
    } on LocalDatabaseException catch (error) {
      throw TradingException(error.message);
    } on DatabaseException catch (error) {
      throw TradingException('$failureMessage: $error');
    }
  }

  String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
