<?php
declare(strict_types=1);

require_once __DIR__ . '/config.php';

header('Content-Type: application/json; charset=utf-8');
header('Vary: Origin');

$origin = $_SERVER['HTTP_ORIGIN'] ?? '';
$allowedOrigin = preg_match(
    '#\Ahttp://(?:localhost|127\.0\.0\.1)(?::\d+)?\z#',
    $origin
) === 1;
if ($allowedOrigin) {
    header("Access-Control-Allow-Origin: {$origin}");
    header('Access-Control-Allow-Credentials: true');
    header('Access-Control-Allow-Methods: GET, OPTIONS');
    header('Access-Control-Allow-Headers: Content-Type');
}

if (($_SERVER['REQUEST_METHOD'] ?? '') === 'OPTIONS') {
    http_response_code(204);
    exit;
}

function respond(int $status, array $data): void
{
    http_response_code($status);
    echo json_encode($data, JSON_UNESCAPED_SLASHES);
    exit;
}

$secureCookie = (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off');
session_name('TRADING_MANAGEMENT_SESSION');
session_set_cookie_params([
    'lifetime' => 0,
    'path' => '/',
    'secure' => $secureCookie,
    'httponly' => true,
    'samesite' => 'Lax',
]);
session_start();

if (!isset($_SESSION['user_id'])) {
    respond(401, ['message' => 'Please sign in to generate a trading report.']);
}
if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'GET' || ($_GET['action'] ?? '') !== 'report') {
    respond(405, ['message' => 'This API action is not supported.']);
}

$userId = (int) $_SESSION['user_id'];
$accountId = filter_var($_GET['account_id'] ?? null, FILTER_VALIDATE_INT);
$from = (string) ($_GET['from'] ?? '');
$to = (string) ($_GET['to'] ?? '');
if (!$accountId || $accountId < 1) {
    respond(422, ['message' => 'Select a valid trading account.']);
}
foreach (['from' => $from, 'to' => $to] as $label => $date) {
    $parsedDate = DateTimeImmutable::createFromFormat('!Y-m-d', $date);
    if (!$parsedDate || $parsedDate->format('Y-m-d') !== $date) {
        respond(422, ['message' => "Enter a valid report {$label} date."]);
    }
}
if ($from > $to) {
    respond(422, ['message' => 'The report start date must be on or before its end date.']);
}

try {
    $pdo = database();
    $accountStatement = $pdo->prepare(
        'SELECT id, account_name AS name, currency FROM trading_accounts '
        . 'WHERE id = :account_id AND user_id = :user_id'
    );
    $accountStatement->execute(['account_id' => $accountId, 'user_id' => $userId]);
    $account = $accountStatement->fetch();
    if (!$account) {
        respond(404, ['message' => 'The selected trading account was not found.']);
    }

    $tradeStatement = $pdo->prepare(
        'SELECT id, asset, trade_date, trade_type, volume, entry_price, '
        . 'stop_loss_price, take_profit_price, realized_pnl FROM trades '
        . 'WHERE user_id = :user_id AND account_id = :account_id '
        . 'AND trade_date BETWEEN :from_date AND :to_date '
        . 'ORDER BY trade_date, id'
    );
    $tradeStatement->execute([
        'user_id' => $userId,
        'account_id' => $accountId,
        'from_date' => $from,
        'to_date' => $to,
    ]);
    $trades = $tradeStatement->fetchAll();
    foreach ($trades as &$trade) {
        $trade['id'] = (int) $trade['id'];
    }
    unset($trade);

    $summaryStatement = $pdo->prepare(
        'SELECT COUNT(*) AS trade_count, '
        . 'COALESCE(SUM(CASE WHEN realized_pnl > 0 THEN 1 ELSE 0 END), 0) AS wins, '
        . 'COALESCE(SUM(CASE WHEN realized_pnl < 0 THEN 1 ELSE 0 END), 0) AS losses, '
        . 'COALESCE(SUM(CASE WHEN realized_pnl = 0 THEN 1 ELSE 0 END), 0) AS breakeven, '
        . 'COALESCE(SUM(realized_pnl), 0) AS net_pnl '
        . 'FROM trades WHERE user_id = :user_id AND account_id = :account_id '
        . 'AND trade_date BETWEEN :from_date AND :to_date'
    );
    $summaryStatement->execute([
        'user_id' => $userId,
        'account_id' => $accountId,
        'from_date' => $from,
        'to_date' => $to,
    ]);
    $summary = $summaryStatement->fetch();
    $tradeCount = (int) $summary['trade_count'];
    $wins = (int) $summary['wins'];
    $losses = (int) $summary['losses'];
    $decisiveTrades = $wins + $losses;

    $assetStatement = $pdo->prepare(
        'SELECT asset, COUNT(*) AS trade_count, '
        . 'COALESCE(SUM(realized_pnl), 0) AS net_pnl, '
        . 'COALESCE(SUM(CASE WHEN realized_pnl > 0 THEN 1 ELSE 0 END), 0) AS wins, '
        . 'COALESCE(SUM(CASE WHEN realized_pnl < 0 THEN 1 ELSE 0 END), 0) AS losses, '
        . 'COALESCE(SUM(CASE WHEN realized_pnl = 0 THEN 1 ELSE 0 END), 0) AS breakeven '
        . 'FROM trades WHERE user_id = :user_id AND account_id = :account_id '
        . 'AND trade_date BETWEEN :from_date AND :to_date '
        . 'GROUP BY asset ORDER BY trade_count DESC, asset'
    );
    $assetStatement->execute([
        'user_id' => $userId,
        'account_id' => $accountId,
        'from_date' => $from,
        'to_date' => $to,
    ]);
    $assets = $assetStatement->fetchAll();
    foreach ($assets as &$asset) {
        $asset['trade_count'] = (int) $asset['trade_count'];
        $asset['wins'] = (int) $asset['wins'];
        $asset['losses'] = (int) $asset['losses'];
        $asset['breakeven'] = (int) $asset['breakeven'];
    }
    unset($asset);

    $monthlyStatement = $pdo->prepare(
        'SELECT DATE_FORMAT(trade_date, \'%Y-%m\') AS period, '
        . 'SUM(realized_pnl) AS net_pnl FROM trades '
        . 'WHERE user_id = :user_id AND account_id = :account_id '
        . 'AND trade_date BETWEEN :from_date AND :to_date '
        . 'GROUP BY period ORDER BY period'
    );
    $monthlyStatement->execute([
        'user_id' => $userId,
        'account_id' => $accountId,
        'from_date' => $from,
        'to_date' => $to,
    ]);
    $progress = [];
    $cumulativePnl = 0.0;
    foreach ($monthlyStatement->fetchAll() as $month) {
        $cumulativePnl += (float) $month['net_pnl'];
        $progress[] = [
            'period' => $month['period'],
            'cumulative_pnl' => round($cumulativePnl, 2),
        ];
    }

    respond(200, [
        'account' => [
            'id' => (int) $account['id'],
            'name' => $account['name'],
            'currency' => $account['currency'],
        ],
        'range' => ['from' => $from, 'to' => $to],
        'summary' => [
            'trade_count' => $tradeCount,
            'wins' => $wins,
            'losses' => $losses,
            'breakeven' => (int) $summary['breakeven'],
            'net_pnl' => $summary['net_pnl'],
            'expectancy' => $tradeCount > 0
                ? round((float) $summary['net_pnl'] / $tradeCount, 2)
                : 0.0,
            'win_rate' => $decisiveTrades > 0
                ? round($wins * 100 / $decisiveTrades, 2)
                : 0.0,
        ],
        'assets' => $assets,
        'progress' => $progress,
        'trades' => $trades,
    ]);
} catch (PDOException $error) {
    error_log($error->getMessage());
    respond(500, ['message' => 'Unable to generate your trading report.']);
}
