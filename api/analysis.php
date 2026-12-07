<?php
declare(strict_types=1);

require_once __DIR__ . '/config.php';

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

header('Content-Type: application/json; charset=utf-8');

function respond(int $status, array $data): void
{
    http_response_code($status);
    echo json_encode($data, JSON_UNESCAPED_SLASHES);
    exit;
}

function analysis_row(PDO $pdo, int $userId, int $accountId, int $analysisId): ?array
{
    $statement = $pdo->prepare(
        'SELECT a.id, a.trade_id, a.higher_description, a.middle_description, '
        . 'a.lower_description, a.created_at, t.asset, t.trade_date, '
        . 't.trade_type, t.realized_pnl '
        . 'FROM trading_analyses a '
        . 'JOIN trades t ON t.id = a.trade_id AND t.user_id = a.user_id '
        . 'AND t.account_id = a.account_id '
        . 'WHERE a.id = :analysis_id AND a.user_id = :user_id '
        . 'AND a.account_id = :account_id'
    );
    $statement->execute([
        'analysis_id' => $analysisId,
        'user_id' => $userId,
        'account_id' => $accountId,
    ]);
    $analysis = $statement->fetch();
    if (!$analysis) {
        return null;
    }

    $analysis['id'] = (int) $analysis['id'];
    $analysis['trade_id'] = (int) $analysis['trade_id'];
    $analysis['realized_pnl'] = (string) $analysis['realized_pnl'];
    $analysis['result'] = (float) $analysis['realized_pnl'] < 0
        ? 'Loss'
        : ((float) $analysis['realized_pnl'] > 0 ? 'Profit' : 'Breakeven');

    return $analysis;
}

function validate_image_upload(string $field): array
{
    $file = $_FILES[$field] ?? null;
    if (!is_array($file) || ($file['error'] ?? UPLOAD_ERR_NO_FILE) !== UPLOAD_ERR_OK) {
        throw new InvalidArgumentException('Choose an image for every timeframe.');
    }
    if (!isset($file['tmp_name'], $file['size']) || $file['size'] < 1) {
        throw new InvalidArgumentException('One of the uploaded images is empty.');
    }
    if ($file['size'] > 5 * 1024 * 1024) {
        throw new InvalidArgumentException('Each image must be 5 MB or smaller.');
    }

    $image = getimagesize($file['tmp_name']);
    $mime = (new finfo(FILEINFO_MIME_TYPE))->file($file['tmp_name']);
    $extensions = [
        'image/jpeg' => 'jpg',
        'image/png' => 'png',
        'image/webp' => 'webp',
    ];
    if (
        !$image
        || !is_string($mime)
        || !isset($extensions[$mime])
        || ($image['mime'] ?? '') !== $mime
    ) {
        throw new InvalidArgumentException('Images must be valid JPEG, PNG, or WebP files.');
    }

    return [
        'temporary_path' => $file['tmp_name'],
        'extension' => $extensions[$mime],
    ];
}

function analysis_storage_directory(): string
{
    $directory = getenv('TRADING_UPLOAD_DIRECTORY');
    if (!$directory) {
        $directory = dirname(__DIR__, 2)
            . DIRECTORY_SEPARATOR . 'trading_management_uploads';
    }
    return $directory;
}

function remove_uploaded_files(array $paths): void
{
    foreach ($paths as $path) {
        if (is_file($path) && !unlink($path)) {
            error_log('Unable to remove an incomplete trading analysis image.');
        }
    }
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
    respond(401, ['message' => 'Please sign in to access trading analysis.']);
}
$userId = (int) $_SESSION['user_id'];
$action = $_GET['action'] ?? '';
$method = $_SERVER['REQUEST_METHOD'] ?? '';

if ($action === 'list' && $method === 'GET') {
    $accountId = filter_var($_GET['account_id'] ?? null, FILTER_VALIDATE_INT);
    if (!$accountId || $accountId < 1) {
        respond(422, ['message' => 'Select a valid trading account.']);
    }
    try {
        $statement = database()->prepare(
            'SELECT a.id FROM trading_analyses a '
            . 'JOIN trades t ON t.id = a.trade_id AND t.user_id = a.user_id '
            . 'AND t.account_id = a.account_id '
            . 'WHERE a.user_id = :user_id AND a.account_id = :account_id '
            . 'ORDER BY a.created_at DESC, a.id DESC'
        );
        $statement->execute(['user_id' => $userId, 'account_id' => $accountId]);
        $analyses = [];
        foreach ($statement->fetchAll() as $row) {
            $analysis = analysis_row(
                database(),
                $userId,
                $accountId,
                (int) $row['id']
            );
            if ($analysis !== null) {
                $analyses[] = $analysis;
            }
        }
        respond(200, ['analyses' => $analyses]);
    } catch (PDOException $error) {
        error_log($error->getMessage());
        respond(500, ['message' => 'Unable to load trading analysis.']);
    }
}

if ($action !== 'create' || $method !== 'POST') {
    respond(405, ['message' => 'This API action is not supported.']);
}
if (!$allowedOrigin) {
    respond(403, ['message' => 'This request origin is not allowed.']);
}

$tradeId = filter_var($_POST['trade_id'] ?? null, FILTER_VALIDATE_INT);
if (!$tradeId || $tradeId < 1) {
    respond(422, ['message' => 'Select an Asset Record trade to link this analysis to.']);
}
$accountId = filter_var($_POST['account_id'] ?? null, FILTER_VALIDATE_INT);
if (!$accountId || $accountId < 1) {
    respond(422, ['message' => 'Select a valid trading account.']);
}

$descriptions = [];
foreach (['higher', 'middle', 'lower'] as $timeframe) {
    $description = trim((string) ($_POST[$timeframe . '_description'] ?? ''));
    if ($description === '' || strlen($description) > 5000) {
        respond(422, [
            'message' => ucfirst($timeframe)
                . ' timeframe description is required and must be 5,000 characters or fewer.',
        ]);
    }
    $descriptions[$timeframe] = $description;
}

$pdo = database();
$tradeStatement = $pdo->prepare(
    'SELECT id FROM trades '
    . 'WHERE id = :trade_id AND user_id = :user_id AND account_id = :account_id'
);
$tradeStatement->execute([
    'trade_id' => $tradeId,
    'user_id' => $userId,
    'account_id' => $accountId,
]);
if (!$tradeStatement->fetch()) {
    respond(404, ['message' => 'That Asset Record trade was not found.']);
}

$files = [];
try {
    foreach (['higher', 'middle', 'lower'] as $timeframe) {
        $files[$timeframe] = validate_image_upload($timeframe . '_image');
    }
} catch (InvalidArgumentException $error) {
    respond(422, ['message' => $error->getMessage()]);
}

$directory = analysis_storage_directory();
if (!is_dir($directory) && !mkdir($directory, 0750, true) && !is_dir($directory)) {
    respond(500, ['message' => 'Unable to prepare private image storage.']);
}
if (!is_writable($directory)) {
    respond(500, ['message' => 'Private image storage is not writable by Apache.']);
}

$savedPaths = [];
try {
    $storedNames = [];
    foreach ($files as $timeframe => $file) {
        $filename = bin2hex(random_bytes(16)) . '.' . $file['extension'];
        $destination = $directory . DIRECTORY_SEPARATOR . $filename;
        if (!move_uploaded_file($file['temporary_path'], $destination)) {
            throw new RuntimeException('Unable to save an uploaded timeframe image.');
        }
        $savedPaths[] = $destination;
        $storedNames[$timeframe] = $filename;
    }

    $pdo->beginTransaction();
    $statement = $pdo->prepare(
        'INSERT INTO trading_analyses '
        . '(user_id, account_id, trade_id, higher_image_path, higher_description, '
        . 'middle_image_path, middle_description, lower_image_path, lower_description) '
        . 'VALUES (:user_id, :account_id, :trade_id, :higher_image_path, :higher_description, '
        . ':middle_image_path, :middle_description, :lower_image_path, :lower_description)'
    );
    $statement->execute([
        'user_id' => $userId,
        'account_id' => $accountId,
        'trade_id' => $tradeId,
        'higher_image_path' => $storedNames['higher'],
        'higher_description' => $descriptions['higher'],
        'middle_image_path' => $storedNames['middle'],
        'middle_description' => $descriptions['middle'],
        'lower_image_path' => $storedNames['lower'],
        'lower_description' => $descriptions['lower'],
    ]);
    $analysisId = (int) $pdo->lastInsertId();
    $analysis = analysis_row($pdo, $userId, $accountId, $analysisId);
    $pdo->commit();

    respond(201, ['analysis' => $analysis]);
} catch (PDOException $error) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    remove_uploaded_files($savedPaths);
    error_log($error->getMessage());
    respond(500, ['message' => 'Unable to save this trading analysis.']);
} catch (RuntimeException $error) {
    if ($pdo->inTransaction()) {
        $pdo->rollBack();
    }
    remove_uploaded_files($savedPaths);
    error_log($error->getMessage());
    respond(500, ['message' => 'Unable to save the uploaded timeframe images.']);
}
