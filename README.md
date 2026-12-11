# Trading Management

Flutter Web trading journal backed by PHP and MySQL in XAMPP.

## Local setup

1. Start Apache and MySQL from the XAMPP Control Panel.
2. The database is `trading_management`. The authentication module uses its
   `users` table. The journal uses `trading_accounts`, `trades`,
   `trading_analyses`, and `cash_movements`.
3. On a new database, apply `api/schema.sql` after creating the `users` table.
   For an existing installation, back up `trading_management` and run
   `api/migration_multi_accounts.sql` once. It preserves current records in
   each user's **Main Account**.
4. Copy the PHP files in `api` to
   `C:\xampp\htdocs\trading_management_api`.
5. The API uses XAMPP's default local MySQL account (`root` with an empty
   password). If your MySQL credentials differ, set `TRADING_DB_HOST`,
   `TRADING_DB_NAME`, `TRADING_DB_USER`, and `TRADING_DB_PASSWORD` in the
   Apache/PHP environment.
6. Open the app in Chrome at
   `http://localhost/trading_management_app/`.
7. To rebuild the XAMPP-hosted app, run
   `flutter build web --release --base-href /trading_management_app/` and copy
   the contents of `build\web` to
   `C:\xampp\htdocs\trading_management_app`.
8. For development, run the app from this directory with `flutter run -d chrome`.

## Android

The Android app stores its accounts, trades, deposits, analysis descriptions and
images, and local sign-in details in SQLite on the phone. It works without
XAMPP or an internet connection. Data is only on that device; it is not synced
to the web app or other phones. Existing XAMPP records are not imported, and
uninstalling the app may remove its local data.

Build an installable APK with:

```powershell
flutter build apk --release
```

The APK is written to `build\app\outputs\flutter-apk\app-release.apk`.

The default release APK is debug-signed for local installation; configure a
private release signing key before publishing it.

## Asset Record

After signing in, create or select a named USD account. Each account keeps its
own starting balance, trades, analyses, deposits, withdrawals, and performance
history. Record each trade's asset, date, Buy/Sell type, volume, entry,
stop-loss and take-profit prices, plus its realized profit/loss. Enter losses
as negative values, profits as positive values, and breakeven as zero. The
current balance is calculated from the starting balance, trade results, and
cash movements. Trade history shows the result in red for losses, green for
profits, and grey for breakeven. The existing account is migrated to
**Main Account** without changing its records.

## Trading Analysis

Open **Trading Analysis** from the app navigation and link an analysis to one
of your Asset Record trades. Upload one JPEG, PNG, or WebP image (up to 5 MB)
and add a description for each higher, middle, and lower timeframe. The
analysis card shows all three images and descriptions, with the linked trade's
profit/loss/breakeven result.

On Android, analysis images are stored in the phone's local SQLite database.
On the web app, images are stored outside Apache's public document root and can
only be retrieved by the signed-in user who owns the analysis. The API creates
`C:\xampp\trading_management_uploads` when the first web analysis is saved. To
use a different private storage location, set `TRADING_UPLOAD_DIRECTORY` in
the Apache/PHP environment.

## Edge

The **Edge** page charts monthly deposits and withdrawals, assets traded,
win/loss/breakeven counts, and cumulative realized trading P/L. The starting
balance is shown as the opening deposit. Additional deposits and withdrawals
are recorded with a date, amount, and optional note; the current balance
includes those cash movements and realized P/L. Trading progress excludes
cash movements. Trading edge is expectancy (average realized P/L per trade),
with win rate, average win/loss, and profit factor shown as supporting metrics.
All figures are scoped to the selected account.

## Reports and settings

**Reports** provides a date-filtered performance summary, cumulative trading
progress, results by asset, and trade history. Export the selected report as
CSV or PDF. **Settings** lets users update their profile and password and
choose system, light, or dark appearance. Appearance is saved in the current
browser; account currency is USD.

The web app calls the `auth.php`, `trade.php`, `analysis.php`,
`analysis-image.php`, `edge.php`, `accounts.php`, and `reports.php` endpoints
under `http://localhost/trading_management_api`. The API allows browser
requests from `localhost` and `127.0.0.1` for local development.
