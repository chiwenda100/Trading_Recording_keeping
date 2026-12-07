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
    respond(401, ['message' => 'Please sign in to manage trading accounts.']);
}
$userId = (int) $_SESSION['user_id'];
$action = $_GET['action'] ?? '';
$method = $_SERVER['REQUEST_METHOD'] ?? '';

if ($action === 'list' && $method === 'GET') {
    try {
        $pdo = database();
        $statement = $pdo->prepare(
            'SELECT id, account_name AS name, currency, starting_balance '
            . 'FROM trading_accounts WHERE user_id = :user_id '
            . 'ORDER BY id'
        );
        $statement->execute(['user_id' => $userId]);
        $accounts = $statement->fetchAll();
        foreach ($accounts as &$account) {
            $account['id'] = (int) $account['id'];
        }
        unset($account);
        respond(200, ['accounts' => $accounts]);
    } catch (PDOException $error) {
        error_log($error->getMessage());
        respond(500, ['message' => 'Unable to load your trading accounts.']);
    }
}

if ($action !== 'create' || $method !== 'POST') {
    respond(405, ['message' => 'This API action is not supported.']);
}
if (!$allowedOrigin) {
    respond(403, ['message' => 'This request origin is not allowed.']);
}

$input = json_decode(file_get_contents('php://input'), true);
if (!is_array($input)) {
    respond(400, ['message' => 'Send a valid JSON request.']);
}

$name = trim((string) ($input['name'] ?? ''));
if ($name === '' || strlen($name) > 100) {
    respond(422, ['message' => 'Enter an account name of 1 to 100 characters.']);
}
$startingBalance = trim((string) ($input['starting_balance'] ?? ''));
if (
    !preg_match('/\A\d{1,18}(?:\.\d{1,2})?\z/D', $startingBalance)
) {
    respond(422, ['message' => 'Enter a valid starting balance with up to 2 decimal places.']);
}

try {
    $statement = database()->prepare(
        'INSERT INTO trading_accounts (user_id, account_name, currency, starting_balance) '
        . 'VALUES (:user_id, :name, \'USD\', :starting_balance)'
    );
    $statement->execute([
        'user_id' => $userId,
        'name' => $name,
        'starting_balance' => $startingBalance,
    ]);
    respond(201, [
        'account' => [
            'id' => (int) $pdo->lastInsertId(),
            'name' => $name,
            'currency' => 'USD',
            'starting_balance' => $startingBalance,
        ],
    ]);
} catch (PDOException $error) {
    error_log($error->getMessage());
    if (($error->errorInfo[1] ?? null) === 1062) {
        respond(409, ['message' => 'An account with that name already exists.']);
    }
    respond(500, ['message' => 'Unable to create the trading account.']);
}
