import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

class LocalDatabaseException implements Exception {
  const LocalDatabaseException(this.message);

  final String message;

  @override
  String toString() => message;
}

class LocalDatabase {
  LocalDatabase._();

  static final LocalDatabase instance = LocalDatabase._();

  Database? _database;

  Future<Database> get database async {
    final existing = _database;
    if (existing != null) return existing;

    final directory = await getDatabasesPath();
    final opened = await openDatabase(
      path.join(directory, 'trading_management.db'),
      version: 1,
      onConfigure: (database) async {
        await database.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _createSchema,
    );
    _database = opened;
    return opened;
  }

  Future<void> close() async {
    final opened = _database;
    if (opened == null) return;
    await opened.close();
    _database = null;
  }

  Future<int> currentUserId() async {
    final database = await this.database;
    final session = await database.query(
      'app_settings',
      columns: const ['value'],
      where: 'key = ?',
      whereArgs: const ['current_user_id'],
      limit: 1,
    );
    if (session.isEmpty) {
      throw const LocalDatabaseException('Please sign in to continue.');
    }

    final id = int.tryParse(session.first['value'] as String);
    if (id == null) {
      throw const LocalDatabaseException(
        'The saved local session is invalid. Sign in again.',
      );
    }
    return id;
  }

  Future<void> setCurrentUserId(DatabaseExecutor database, int id) async {
    await database.insert('app_settings', {
      'key': 'current_user_id',
      'value': '$id',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> clearCurrentUser(DatabaseExecutor database) async {
    await database.delete(
      'app_settings',
      where: 'key = ?',
      whereArgs: const ['current_user_id'],
    );
  }

  Future<void> _createSchema(Database database, int version) async {
    await database.execute('''
      CREATE TABLE local_users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        email TEXT NOT NULL COLLATE NOCASE UNIQUE,
        password_salt TEXT NOT NULL,
        password_hash TEXT NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE trading_accounts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL REFERENCES local_users(id) ON DELETE CASCADE,
        account_name TEXT NOT NULL,
        currency TEXT NOT NULL DEFAULT 'USD',
        starting_balance REAL NOT NULL,
        created_at TEXT NOT NULL,
        UNIQUE(user_id, account_name)
      )
    ''');
    await database.execute('''
      CREATE TABLE trades (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL REFERENCES local_users(id) ON DELETE CASCADE,
        account_id INTEGER NOT NULL REFERENCES trading_accounts(id) ON DELETE CASCADE,
        asset TEXT NOT NULL,
        trade_date TEXT NOT NULL,
        trade_type TEXT NOT NULL CHECK(trade_type IN ('Buy', 'Sell')),
        volume REAL NOT NULL,
        entry_price REAL NOT NULL,
        stop_loss_price REAL NOT NULL,
        take_profit_price REAL NOT NULL,
        realized_pnl REAL NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE cash_movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL REFERENCES local_users(id) ON DELETE CASCADE,
        account_id INTEGER NOT NULL REFERENCES trading_accounts(id) ON DELETE CASCADE,
        movement_type TEXT NOT NULL CHECK(movement_type IN ('Deposit', 'Withdrawal')),
        amount REAL NOT NULL,
        movement_date TEXT NOT NULL,
        note TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE trading_analyses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL REFERENCES local_users(id) ON DELETE CASCADE,
        account_id INTEGER NOT NULL REFERENCES trading_accounts(id) ON DELETE CASCADE,
        trade_id INTEGER NOT NULL REFERENCES trades(id) ON DELETE CASCADE,
        higher_image BLOB NOT NULL,
        higher_description TEXT NOT NULL,
        middle_image BLOB NOT NULL,
        middle_description TEXT NOT NULL,
        lower_image BLOB NOT NULL,
        lower_description TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
    await database.execute(
      'CREATE INDEX trades_account_date_index '
      'ON trades(account_id, trade_date, id)',
    );
    await database.execute(
      'CREATE INDEX cash_movements_account_date_index '
      'ON cash_movements(account_id, movement_date, id)',
    );
    await database.execute(
      'CREATE INDEX trading_analyses_account_created_index '
      'ON trading_analyses(account_id, created_at, id)',
    );
  }
}
