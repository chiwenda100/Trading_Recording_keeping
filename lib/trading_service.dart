import 'dart:convert';

import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;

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
      throw const TradingException('The server returned an invalid account list.');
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
  TradingService() : _client = BrowserClient()..withCredentials = true;

  static final Uri _endpoint =
      Uri.parse('http://localhost/trading_management_api/trade.php');
  static final Uri _accountsEndpoint =
      Uri.parse('http://localhost/trading_management_api/accounts.php');

  final http.Client _client;

  Future<List<TradingAccountSummary>> loadAccounts() async {
    final data = await _request(_accountsEndpoint, 'GET', 'list');
    final accounts = data['accounts'];
    if (accounts is! List<dynamic>) {
      throw const TradingException('The server returned an invalid account list.');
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
