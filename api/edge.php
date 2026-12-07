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
    header('Access-Control-Allow-Methods: GET, POST, OPTIONS');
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

function json_body(): array
{
    $input = json_decode(file_get_contents('php://input'), true);
    if (!is_array($input)) {
        respond(400, ['message' => 'Send a valid JSON request.']);
    }
    return $input;
}

function decimal_amount(array $input): string
{
    $amount = trim((string) ($input['amount'] ?? ''));
    if (!preg_match('/\A\d{1,18}(?:\.\d{1,2})?\z/D', $amount)) {
        respond(422, ['message' => 'Enter a valid amount with up to 2 decimal places.']);
    }
    if (!preg_match('/[1-9]/', $amount)) {
        respond(422, ['message' => 'The amount must be greater than zero.']);
    }
    return $amount;
}

function dashboard_data(PDO $pdo, int $userId, int $accountId): array
{
    $accountStatement = $pdo->prepare(
        'SELECT id, account_name, currency, starting_balance, created_at '
        . 'FROM trading_accounts WHERE id = :account_id AND user_id = :user_id'
    );
    $accountStatement->execute(['account_id' => $accountId, 'user_id' => $userId]);
    $account = $accountStatement->fetch();
    if (!$account) {
        respond(404, ['message' => 'The selected trading account was not found.']);
    }

    $tradeStatement = $pdo->prepare(
        'SELECT COUNT(*) AS trade_count, '
        . 'COALESCE(SUM(realized_pnl), 0) AS net_pnl, '
        . 'COALESCE(SUM(CASE WHEN realized_pnl > 0 THEN 1 ELSE 0 END), 0) AS wins, '
        . 'COALESCE(SUM(CASE WHEN realized_pnl < 0 THEN 1 ELSE 0 END), 0) AS losses, '
        . 'COALESCE(SUM(CASE WHEN realized_pnl = 0 THEN 1 ELSE 0 END), 0) AS breakeven, '
        . 'COALESCE(SUM(CASE WHEN realized_pnl > 0 THEN realized_pnl ELSE 0 END), 0) AS win_amount, '
        . 'COALESCE(SUM(CASE WHEN realized_pnl < 0 THEN realized_pnl ELSE 0 END), 0) AS loss_amount '
        . 'FROM trades WHERE user_id = :user_id AND account_id = :account_id'
    );
    $tradeStatement->execute(['user_id' => $userId, 'account_id' => $accountId]);
    $stats = $tradeStatement->fetch();
    $tradeCount = (int) $stats['trade_count'];
    $wins = (int) $stats['wins'];
    $losses = (int) $stats['losses'];
    $breakeven = (int) $stats['breakeven'];
    $netPnl = (float) $stats['net_pnl'];
    $winAmount = (float) $stats['win_amount'];
    $lossAmount = abs((float) $stats['loss_amount']);
    $decisiveTradeCount = $wins + $losses;
    $averageWin = $wins > 0 ? $winAmount / $wins : 0.0;
    $averageLoss = $losses > 0 ? $lossAmount / $losses : 0.0;

    $balanceStatement = $pdo->prepare(
        'SELECT CAST(a.starting_balance + '
        . 'COALESCE((SELECT SUM(CASE WHEN movement_type = \'Deposit\' '
        . 'THEN amount ELSE -amount END) FROM cash_movements '
        . 'WHERE user_id = :cash_user_id AND account_id = :cash_account_id), 0) + '
        . 'COALESCE((SELECT SUM(realized_pnl) FROM trades '
        . 'WHERE user_id = :trade_user_id AND account_id = :trade_account_id), 0) '
        . 'AS DECIMAL(20, 2)) AS balance, '
        . 'CAST(a.starting_balance + '
        . 'COALESCE((SELECT SUM(amount) FROM cash_movements '
        . 'WHERE user_id = :deposit_user_id AND account_id = :deposit_account_id '
        . 'AND movement_type = \'Deposit\'), 0) '
        . 'AS DECIMAL(20, 2)) AS deposits, '
        . 'CAST(COALESCE((SELECT SUM(amount) FROM cash_movements '
        . 'WHERE user_id = :withdrawal_user_id AND account_id = :withdrawal_account_id '
        . 'AND movement_type = \'Withdrawal\'), 0) '
        . 'AS DECIMAL(20, 2)) AS withdrawals '
        . 'FROM trading_accounts a WHERE a.id = :account_id AND a.user_id = :account_user_id'
    );
    $balanceStatement->execute([
        'cash_user_id' => $userId,
        'cash_account_id' => $accountId,
        'trade_user_id' => $userId,
        'trade_account_id' => $accountId,
        'deposit_user_id' => $userId,
        'deposit_account_id' => $accountId,
        'withdrawal_user_id' => $userId,
        'withdrawal_account_id' => $accountId,
        'account_id' => $accountId,
        'account_user_id' => $userId,
    ]);
    $accountTotals = $balanceStatement->fetch();

    $depositStatement = $pdo->prepare(
        'SELECT DATE_FORMAT(cash_date, \'%Y-%m\') AS period, SUM(amount) AS amount '
        . 'FROM ('
        . 'SELECT DATE(created_at) AS cash_date, starting_balance AS amount '
        . 'FROM trading_accounts WHERE id = :account_id AND user_id = :account_user_id '
        . 'UNION ALL '
        . 'SELECT movement_date AS cash_date, amount FROM cash_movements '
        . 'WHERE user_id = :movement_user_id AND account_id = :movement_account_id '
        . 'AND movement_type = \'Deposit\''
        . ') AS deposits GROUP BY period ORDER BY period'
    );
    $depositStatement->execute([
        'account_id' => $accountId,
        'account_user_id' => $userId,
        'movement_user_id' => $userId,
        'movement_account_id' => $accountId,
    ]);

    $withdrawalStatement = $pdo->prepare(
        'SELECT DATE_FORMAT(movement_date, \'%Y-%m\') AS period, '
        . 'SUM(amount) AS amount FROM cash_movements '
        . 'WHERE user_id = :user_id AND account_id = :account_id '
        . 'AND movement_type = \'Withdrawal\' '
        . 'GROUP BY period ORDER BY period'
    );
    $withdrawalStatement->execute(['user_id' => $userId, 'account_id' => $accountId]);

    $assetStatement = $pdo->prepare(
        'SELECT asset, COUNT(*) AS trade_count, '
        . 'COALESCE(SUM(realized_pnl), 0) AS net_pnl '
        . 'FROM trades WHERE user_id = :user_id AND account_id = :account_id '
        . 'GROUP BY asset ORDER BY trade_count DESC, asset ASC'
    );
    $assetStatement->execute(['user_id' => $userId, 'account_id' => $accountId]);

    $monthlyPnlStatement = $pdo->prepare(
        'SELECT DATE_FORMAT(trade_date, \'%Y-%m\') AS period, '
        . 'SUM(realized_pnl) AS net_pnl FROM trades '
        . 'WHERE user_id = :user_id AND account_id = :account_id '
        . 'GROUP BY period ORDER BY period'
    );
    $monthlyPnlStatement->execute(['user_id' => $userId, 'account_id' => $accountId]);
    $progress = [];
    $cumulativePnl = 0.0;
    foreach ($monthlyPnlStatement->fetchAll() as $month) {
        $cumulativePnl += (float) $month['net_pnl'];
        $progress[] = [
            'period' => $month['period'],
            'cumulative_pnl' => round($cumulativePnl, 2),
        ];
    }

    $cashFlowStatement = $pdo->prepare(
        'SELECT id, movement_type AS type, amount, movement_date AS date, note '
        . 'FROM cash_movements WHERE user_id = :user_id AND account_id = :account_id '
        . 'ORDER BY movement_date DESC, id DESC'
    );
    $cashFlowStatement->execute(['user_id' => $userId, 'account_id' => $accountId]);
    $cashFlows = $cashFlowStatement->fetchAll();
    foreach ($cashFlows as &$cashFlow) {
        $cashFlow['id'] = (int) $cashFlow['id'];
    }
    unset($cashFlow);
    $cashFlows[] = [
        'id' => null,
        'type' => 'Opening deposit',
        'amount' => $account['starting_balance'],
        'date' => substr($account['created_at'], 0, 10),
        'note' => 'Starting balance',
    ];

    return [
        'account' => [
            'id' => (int) $account['id'],
            'name' => $account['account_name'],
            'starting_balance' => $account['starting_balance'],
            'balance' => $accountTotals['balance'],
            'currency' => $account['currency'],
        ],
        'totals' => [
            'deposits' => $accountTotals['deposits'],
            'withdrawals' => $accountTotals['withdrawals'],
        ],
        'metrics' => [
            'trade_count' => $tradeCount,
            'wins' => $wins,
            'losses' => $losses,
            'breakeven' => $breakeven,
            'net_pnl' => round($netPnl, 2),
            'expectancy' => $tradeCount > 0 ? round($netPnl / $tradeCount, 2) : 0.0,
            'win_rate' => $decisiveTradeCount > 0
                ? round($wins * 100 / $decisiveTradeCount, 2)
                : 0.0,
            'average_win' => round($averageWin, 2),
            'average_loss' => round($averageLoss, 2),
            'profit_factor' => $lossAmount > 0 ? round($winAmount / $lossAmount, 2) : null,
        ],
        'deposits_by_month' => $depositStatement->fetchAll(),
        'withdrawals_by_month' => $withdrawalStatement->fetchAll(),
        'assets' => $assetStatement->fetchAll(),
        'outcomes' => [
            ['label' => 'Wins', 'count' => $wins],
            ['label' => 'Losses', 'count' => $losses],
            ['label' => 'Breakeven', 'count' => $breakeven],
        ],
        'progress' => $progress,
        'cash_flows' => $cashFlows,
    ];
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
    respond(401, ['message' => 'Please sign in to view your Edge dashboard.']);
}
$userId = (int) $_SESSION['user_id'];
$action = $_GET['action'] ?? '';
$method = $_SERVER['REQUEST_METHOD'] ?? '';

if ($action === 'dashboard' && $method === 'GET') {
    $accountId = filter_var($_GET['account_id'] ?? null, FILTER_VALIDATE_INT);
    if (!$accountId || $accountId < 1) {
        respond(422, ['message' => 'Select a valid trading account.']);
    }
    try {
        respond(200, dashboard_data(database(), $userId, $accountId));
    } catch (PDOException $error) {
        error_log($error->getMessage());
        respond(500, ['message' => 'Unable to load your trading progress.']);
    }
}

if ($action === 'cash-flow' && $method === 'POST') {
    if (!$allowedOrigin) {
        respond(403, ['message' => 'This request origin is not allowed.']);
    }
    $input = json_body();
    $accountId = filter_var($input['account_id'] ?? null, FILTER_VALIDATE_INT);
    if (!$accountId || $accountId < 1) {
        respond(422, ['message' => 'Select a valid trading account.']);
    }
    $type = $input['type'] ?? '';
    if (!in_array($type, ['Deposit', 'Withdrawal'], true)) {
        respond(422, ['message' => 'Choose Deposit or Withdrawal.']);
    }
    $amount = decimal_amount($input);
    $date = (string) ($input['date'] ?? '');
    $parsedDate = DateTimeImmutable::createFromFormat('!Y-m-d', $date);
    if (!$parsedDate || $parsedDate->format('Y-m-d') !== $date) {
        respond(422, ['message' => 'Enter a valid cash movement date.']);
    }
    $note = trim((string) ($input['note'] ?? ''));
    if (strlen($note) > 255) {
        respond(422, ['message' => 'The note must be 255 characters or fewer.']);
    }

    try {
        $pdo = database();
        $accountStatement = $pdo->prepare(
            'SELECT id FROM trading_accounts WHERE id = :account_id AND user_id = :user_id'
        );
        $accountStatement->execute(['account_id' => $accountId, 'user_id' => $userId]);
        if (!$accountStatement->fetch()) {
            respond(404, ['message' => 'The selected trading account was not found.']);
        }

        $statement = $pdo->prepare(
            'INSERT INTO cash_movements '
            . '(user_id, account_id, movement_type, amount, movement_date, note) '
            . 'VALUES (:user_id, :account_id, :type, :amount, :date, :note)'
        );
        $statement->execute([
            'user_id' => $userId,
            'account_id' => $accountId,
            'type' => $type,
            'amount' => $amount,
            'date' => $date,
            'note' => $note === '' ? null : $note,
        ]);
        respond(201, ['message' => $type . ' recorded.']);
    } catch (PDOException $error) {
        error_log($error->getMessage());
        respond(500, ['message' => 'Unable to record this cash movement.']);
    }
}

respond(405, ['message' => 'This API action is not supported.']);
