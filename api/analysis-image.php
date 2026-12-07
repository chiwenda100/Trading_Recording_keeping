<?php
declare(strict_types=1);

require_once __DIR__ . '/config.php';

header('Vary: Origin');
$origin = $_SERVER['HTTP_ORIGIN'] ?? '';
if (preg_match('#\Ahttp://(?:localhost|127\.0\.0\.1)(?::\d+)?\z#', $origin)) {
    header("Access-Control-Allow-Origin: {$origin}");
    header('Access-Control-Allow-Credentials: true');
    header('Access-Control-Allow-Methods: GET, OPTIONS');
    header('Access-Control-Allow-Headers: Content-Type');
}

if (($_SERVER['REQUEST_METHOD'] ?? '') === 'OPTIONS') {
    http_response_code(204);
    exit;
}
if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'GET') {
    image_error(405, 'This API action is not supported.');
}

function image_error(int $status, string $message): void
{
    http_response_code($status);
    header('Content-Type: application/json; charset=utf-8');
    echo json_encode(['message' => $message]);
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
    image_error(401, 'Please sign in to view this analysis image.');
}

$analysisId = filter_var($_GET['id'] ?? null, FILTER_VALIDATE_INT);
$timeframe = $_GET['timeframe'] ?? '';
$columns = [
    'higher' => 'higher_image_path',
    'middle' => 'middle_image_path',
    'lower' => 'lower_image_path',
];
if (!$analysisId || $analysisId < 1 || !isset($columns[$timeframe])) {
    image_error(404, 'Analysis image not found.');
}

try {
    $statement = database()->prepare(
        'SELECT ' . $columns[$timeframe] . ' AS image_path '
        . 'FROM trading_analyses WHERE id = :analysis_id AND user_id = :user_id'
    );
    $statement->execute([
        'analysis_id' => $analysisId,
        'user_id' => (int) $_SESSION['user_id'],
    ]);
    $record = $statement->fetch();
} catch (PDOException $error) {
    error_log($error->getMessage());
    image_error(500, 'Unable to load this analysis image.');
}

if (!$record) {
    image_error(404, 'Analysis image not found.');
}

$filename = $record['image_path'];
if (!preg_match('/\A[a-f0-9]{32}\.(?:jpg|png|webp)\z/', $filename)) {
    image_error(500, 'The stored analysis image path is invalid.');
}
$directory = getenv('TRADING_UPLOAD_DIRECTORY');
if (!$directory) {
    $directory = dirname(__DIR__, 2)
        . DIRECTORY_SEPARATOR . 'trading_management_uploads';
}
$path = $directory . DIRECTORY_SEPARATOR . $filename;
if (!is_file($path) || !is_readable($path)) {
    image_error(404, 'Analysis image is missing from private storage.');
}

$mime = (new finfo(FILEINFO_MIME_TYPE))->file($path);
$allowedMimes = ['image/jpeg', 'image/png', 'image/webp'];
if (!is_string($mime) || !in_array($mime, $allowedMimes, true)) {
    image_error(500, 'The stored analysis image has an unsupported format.');
}

header('Content-Type: ' . $mime);
header('Content-Length: ' . filesize($path));
header('Cache-Control: private, no-store');
header('X-Content-Type-Options: nosniff');
if (!readfile($path)) {
    error_log('Unable to read a trading analysis image.');
}
