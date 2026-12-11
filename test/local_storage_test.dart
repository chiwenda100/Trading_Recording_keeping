import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:trading_management/analysis_service.dart';
import 'package:trading_management/auth_service.dart';
import 'package:trading_management/edge_service.dart';
import 'package:trading_management/local_database.dart';
import 'package:trading_management/reports_service.dart';
import 'package:trading_management/trading_service.dart';

void main() {
  late Directory databaseDirectory;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    databaseDirectory = await Directory.systemTemp.createTemp(
      'trading-management-test-',
    );
    await databaseFactory.setDatabasesPath(databaseDirectory.path);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });

  tearDownAll(() async {
    debugDefaultTargetPlatformOverride = null;
    await LocalDatabase.instance.close();
    await databaseDirectory.delete(recursive: true);
  });

  test('Android services persist the complete journal locally', () async {
    final auth = AuthService();
    final user = await auth.register(
      name: 'Local Trader',
      email: 'trader@example.com',
      password: 'a-secure-password',
    );
    expect((await auth.currentUser())?.id, user.id);

    final trading = TradingService();
    final account = await trading.createAccount(
      name: 'Phone account',
      startingBalance: '1000',
    );
    final savedAccount = await trading.addTrade(
      accountId: account.id,
      asset: 'EURUSD',
      date: '2026-05-10',
      type: 'Buy',
      volume: '0.5',
      entryPrice: '1.1',
      stopLossPrice: '1.09',
      takeProfitPrice: '1.12',
      realizedPnl: '25',
    );
    expect(savedAccount.balance, 1025);

    final edge = EdgeService();
    await edge.recordCashMovement(
      accountId: account.id,
      type: 'Deposit',
      amount: '50',
      date: '2026-05-11',
      note: 'Added funds',
    );
    final dashboard = await edge.loadDashboard(account.id);
    expect(dashboard.balance, 1075);
    expect(dashboard.totalDeposits, 1050);

    final report = await ReportsService().loadReport(
      accountId: account.id,
      from: '2000-01-01',
      to: '2100-01-01',
    );
    expect(report.summary.tradeCount, 1);
    expect(report.summary.netPnl, 25);

    final analysisService = AnalysisService();
    final image = AnalysisImageFile(
      name: 'chart.png',
      bytes: Uint8List.fromList([1, 2, 3]),
    );
    final analysis = await analysisService.saveAnalysis(
      accountId: account.id,
      tradeId: savedAccount.trades.single.id,
      higherImage: image,
      higherDescription: 'Higher view',
      middleImage: image,
      middleDescription: 'Middle view',
      lowerImage: image,
      lowerDescription: 'Lower view',
    );
    expect(
      await analysisService.loadImage(analysis.id, 'middle'),
      Uint8List.fromList([1, 2, 3]),
    );
    expect(
      (await analysisService.loadAnalyses(account.id)).single.id,
      analysis.id,
    );

    await auth.logout();
    expect(await auth.currentUser(), isNull);
    expect(
      (await auth.login(
        email: 'TRADER@example.com',
        password: 'a-secure-password',
      )).id,
      user.id,
    );
    expect((await trading.loadAccounts()).single.id, account.id);
  });
}
