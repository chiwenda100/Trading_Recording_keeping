<?php
declare(strict_types=1);

require_once __DIR__ . '/config.php';

header('Content-Type: application/json; charset=utf-8');
header('Vary: Origin');

$origin = $_SERVER['HTTP_ORIGIN'] ?? '';
if (preg_match('#\Ahttp://(?:localhost|127\.0\.0\.1)(?::\d+)?\z#', $origin)) {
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
    respond(401, ['message' => 'Please sign in to access your trading account.']);
}
$userId = (int) $_SESSION['user_id'];
$action = $_GET['action'] ?? '';
$method = $_SERVER['REQUEST_METHOD'] ?? '';

function request_body(): array
{
    $input = json_decode(file_get_contents('php://input'), true);
    if (!is_array($input)) {
        respond(400, ['message' => 'Send a valid JSON request.']);
    }
    return $input;
}

function decimal_value(
    array $input,
    string $key,
    string $label,
    int $integerDigits,
    int $fractionDigits,
    bool $allowNegative,
    bool $allowZero
): string {
    $value = trim((string) ($input[$key] ?? ''));
    $sign = $allowNegative ? '-?' : '';
    $fraction = $fractionDigits > 0
        ? '(?:\.\d{1,' . $fractionDigits . '})?'
        : '';
    $pattern = '/\A' . $sign . '\d{1,' . $integerDigits . '}' . $fraction . '\z/D';

    if (!preg_match($pattern, $value)) {
        respond(422, ['message' => "Enter a valid {$label}."]);
    }
    if (!$allowZero && !preg_match('/[1-9]/', $value)) {
        respond(422, ['message' => "{$label} must be greater than zero."]);
    }

    return $value;
}

function account_response(PDO $pdo, int $userId, int $accountId): array
{
    $statement = $pdo->prepare(
        'SELECT id, account_name, currency, starting_balance '
        . 'FROM trading_accounts WHERE id = :account_id AND user_id = :user_id'
    );
    $statement->execute(['account_id' => $accountId, 'user_id' => $userId]);
    $account = $statement->fetch();
    if (!$account) {
        respond(404, ['message' => 'The selected trading account was not found.']);
    }

    $tradesStatement = $pdo->prepare(
        'SELECT id, asset, trade_date, trade_type, volume, entry_price, '
        . 'stop_loss_price, take_profit_price, realized_pnl FROM trades '
        . 'WHERE user_id = :user_id AND account_id = :account_id '
        . 'ORDER BY trade_date DESC, id DESC'
    );
    $tradesStatement->execute(['user_id' => $userId, 'account_id' => $accountId]);
    $trades = $tradesStatement->fetchAll();
    foreach ($trades as &$trade) {
        $trade['id'] = (int) $trade['id'];
    }
    unset($trade);

    $balanceStatement = $pdo->prepare(
        'SELECT COALESCE(SUM(realized_pnl), 0) AS total_pnl '
        . 'FROM trades WHERE user_id = :user_id AND account_id = :account_id'
    );
    $balanceStatement->execute(['user_id' => $userId, 'account_id' => $accountId]);
    $totalPnl = $balanceStatement->fetch()['total_pnl'];

    $cashFlowStatement = $pdo->prepare(
        'SELECT COALESCE(SUM(CASE WHEN movement_type = \'Deposit\' '
        . 'THEN amount ELSE -amount END), 0) AS net_movements '
        . 'FROM cash_movements WHERE user_id = :user_id AND account_id = :account_id'
    );
    $cashFlowStatement->execute(['user_id' => $userId, 'account_id' => $accountId]);
    $netMovements = $cashFlowStatement->fetch()['net_movements'];

    $balanceStatement = $pdo->prepare(
        'SELECT CAST(starting_balance + :total_pnl + :net_movements '
        . 'AS DECIMAL(20, 2)) AS balance '
        . 'FROM trading_accounts WHERE id = :account_id AND user_id = :user_id'
    );
    $balanceStatement->execute([
        'total_pnl' => $totalPnl,
        'net_movements' => $netMovements,
        'account_id' => $accountId,
        'user_id' => $userId,
    ]);

    return [
        'account' => [
            'id' => (int) $account['id'],
            'name' => $account['account_name'],
            'starting_balance' => $account['starting_balance'],
            'balance' => $balanceStatement->fetch()['balance'],
            'currency' => $account['currency'],
        ],
        'trades' => $trades,
    ];
}

if ($action === 'account' && $method === 'GET') {
    $accountId = filter_var($_GET['account_id'] ?? null, FILTER_VALIDATE_INT);
    if (!$accountId || $accountId < 1) {
        respond(422, ['message' => 'Select a valid trading account.']);
    }
    try {
        respond(200, account_response(database(), $userId, $accountId));
    } catch (PDOException $error) {
        error_log($error->getMessage());
        respond(500, ['message' => 'Unable to load your trading account.']);
    }
}

if ($action === 'trades' && $method === 'POST') {
    $input = request_body();
    $accountId = filter_var($input['account_id'] ?? null, FILTER_VALIDATE_INT);
    if (!$accountId || $accountId < 1) {
        respond(422, ['message' => 'Select a valid trading account.']);
    }
    $asset = trim((string) ($input['asset'] ?? ''));
    $tradeDate = (string) ($input['trade_date'] ?? '');
    $tradeType = (string) ($input['trade_type'] ?? '');
    if ($asset === '' || strlen($asset) > 100) {
        respond(422, ['message' => 'Enter an asset name of 1 to 100 characters.']);
    }
    $parsedDate = DateTimeImmutable::createFromFormat('!Y-m-d', $tradeDate);
    if (!$parsedDate || $parsedDate->format('Y-m-d') !== $tradeDate) {
        respond(422, ['message' => 'Enter a valid trade date.']);
    }
    if (!in_array($tradeType, ['Buy', 'Sell'], true)) {
        respond(422, ['message' => 'Choose Buy or Sell for the trade type.']);
    }
    $volume = decimal_value($input, 'volume', 'volume', 12, 8, false, false);
    $entryPrice = decimal_value($input, 'entry_price', 'entry price', 12, 8, false, false);
    $stopLossPrice = decimal_value(
        $input,
        'stop_loss_price',
        'stop loss price',
        12,
        8,
        false,
        false
    );
    $takeProfitPrice = decimal_value(
        $input,
        'take_profit_price',
        'take profit price',
        12,
        8,
        false,
        false
    );
    $realizedPnl = decimal_value(
        $input,
        'realized_pnl',
        'realized profit/loss',
        18,
        2,
        true,
        true
    );

    try {
        $pdo = database();
        $accountStatement = $pdo->prepare(
            'SELECT id FROM trading_accounts WHERE id = :account_id AND user_id = :user_id'
        );
        $accountStatement->execute([
            'account_id' => $accountId,
            'user_id' => $userId,
        ]);
        if (!$accountStatement->fetch()) {
            respond(404, ['message' => 'The selected trading account was not found.']);
        }

        $statement = $pdo->prepare(
            'INSERT INTO trades '
            . '(user_id, account_id, asset, trade_date, trade_type, volume, entry_price, '
            . 'stop_loss_price, take_profit_price, realized_pnl) '
            . 'VALUES (:user_id, :account_id, :asset, :trade_date, :trade_type, :volume, '
            . ':entry_price, :stop_loss_price, :take_profit_price, :realized_pnl)'
        );
        $statement->execute([
            'user_id' => $userId,
            'account_id' => $accountId,
            'asset' => $asset,
            'trade_date' => $tradeDate,
            'trade_type' => $tradeType,
            'volume' => $volume,
            'entry_price' => $entryPrice,
            'stop_loss_price' => $stopLossPrice,
            'take_profit_price' => $takeProfitPrice,
            'realized_pnl' => $realizedPnl,
        ]);
        respond(201, account_response($pdo, $userId, $accountId));
    } catch (PDOException $error) {
        error_log($error->getMessage());
        respond(500, ['message' => 'Unable to save this trade.']);
    }
}

respond(405, ['message' => 'This API action is not supported.']);
