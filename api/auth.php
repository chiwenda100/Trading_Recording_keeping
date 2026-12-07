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

$action = $_GET['action'] ?? '';
$method = $_SERVER['REQUEST_METHOD'] ?? '';

if ($action === 'me' && $method === 'GET') {
    if (!isset($_SESSION['user_id'])) {
        respond(200, ['authenticated' => false]);
    }

    try {
        $statement = database()->prepare(
            'SELECT id, name, email FROM users WHERE id = :id'
        );
        $statement->execute(['id' => $_SESSION['user_id']]);
        $user = $statement->fetch();
        if (!$user) {
            unset($_SESSION['user_id']);
            respond(200, ['authenticated' => false]);
        }
        $user['id'] = (int) $user['id'];
        respond(200, ['authenticated' => true, 'user' => $user]);
    } catch (PDOException $error) {
        error_log($error->getMessage());
        respond(500, ['message' => 'Unable to check the current session.']);
    }
}

if ($action === 'logout' && $method === 'POST') {
    $_SESSION = [];
    if (ini_get('session.use_cookies')) {
        $cookie = session_get_cookie_params();
        setcookie(session_name(), '', [
            'expires' => time() - 42000,
            'path' => $cookie['path'],
            'secure' => $cookie['secure'],
            'httponly' => $cookie['httponly'],
            'samesite' => $cookie['samesite'] ?? 'Lax',
        ]);
    }
    session_destroy();
    respond(200, ['message' => 'Signed out.']);
}

if (in_array($action, ['update-profile', 'change-password'], true) && $method === 'POST') {
    if (!isset($_SESSION['user_id'])) {
        respond(401, ['message' => 'Please sign in to update your profile.']);
    }
    if (!$allowedOrigin) {
        respond(403, ['message' => 'This request origin is not allowed.']);
    }
    $input = json_decode(file_get_contents('php://input'), true);
    if (!is_array($input)) {
        respond(400, ['message' => 'Send a valid JSON request.']);
    }

    try {
        $pdo = database();
        $userId = (int) $_SESSION['user_id'];
        if ($action === 'update-profile') {
            $name = trim((string) ($input['name'] ?? ''));
            $email = strtolower(trim((string) ($input['email'] ?? '')));
            if ($name === '' || strlen($name) > 100) {
                respond(422, ['message' => 'Enter a name of 1 to 100 characters.']);
            }
            if (!filter_var($email, FILTER_VALIDATE_EMAIL)) {
                respond(422, ['message' => 'Enter a valid email address.']);
            }

            $statement = $pdo->prepare(
                'UPDATE users SET name = :name, email = :email WHERE id = :id'
            );
            $statement->execute([
                'name' => $name,
                'email' => $email,
                'id' => $userId,
            ]);
            respond(200, [
                'user' => ['id' => $userId, 'name' => $name, 'email' => $email],
            ]);
        }

        $currentPassword = (string) ($input['current_password'] ?? '');
        $newPassword = (string) ($input['new_password'] ?? '');
        if (strlen($newPassword) < 8) {
            respond(422, ['message' => 'Use a new password of at least 8 characters.']);
        }
        $statement = $pdo->prepare(
            'SELECT password_hash FROM users WHERE id = :id'
        );
        $statement->execute(['id' => $userId]);
        $record = $statement->fetch();
        if (!$record || !password_verify($currentPassword, $record['password_hash'])) {
            respond(401, ['message' => 'Your current password is incorrect.']);
        }

        $statement = $pdo->prepare(
            'UPDATE users SET password_hash = :password_hash WHERE id = :id'
        );
        $statement->execute([
            'password_hash' => password_hash($newPassword, PASSWORD_DEFAULT),
            'id' => $userId,
        ]);
        respond(200, ['message' => 'Your password has been updated.']);
    } catch (PDOException $error) {
        error_log($error->getMessage());
        if (($error->errorInfo[1] ?? null) === 1062) {
            respond(409, ['message' => 'An account with this email already exists.']);
        }
        respond(500, ['message' => 'The profile update could not be completed.']);
    }
}

if (!in_array($action, ['register', 'login'], true) || $method !== 'POST') {
    respond(405, ['message' => 'This API action is not supported.']);
}

$input = json_decode(file_get_contents('php://input'), true);
if (!is_array($input)) {
    respond(400, ['message' => 'Send a valid JSON request.']);
}

$email = strtolower(trim((string) ($input['email'] ?? '')));
$password = (string) ($input['password'] ?? '');
if (!filter_var($email, FILTER_VALIDATE_EMAIL) || strlen($password) < 8) {
    respond(422, ['message' => 'Enter a valid email and a password of at least 8 characters.']);
}

try {
    $pdo = database();
    if ($action === 'register') {
        $name = trim((string) ($input['name'] ?? ''));
        if ($name === '' || strlen($name) > 100) {
            respond(422, ['message' => 'Enter a name of 1 to 100 characters.']);
        }

        $statement = $pdo->prepare(
            'INSERT INTO users (name, email, password_hash) '
            . 'VALUES (:name, :email, :password_hash)'
        );
        $statement->execute([
            'name' => $name,
            'email' => $email,
            'password_hash' => password_hash($password, PASSWORD_DEFAULT),
        ]);
        $user = [
            'id' => (int) $pdo->lastInsertId(),
            'name' => $name,
            'email' => $email,
        ];
    } else {
        $statement = $pdo->prepare(
            'SELECT id, name, email, password_hash FROM users WHERE email = :email'
        );
        $statement->execute(['email' => $email]);
        $record = $statement->fetch();
        if (!$record || !password_verify($password, $record['password_hash'])) {
            respond(401, ['message' => 'Email or password is incorrect.']);
        }
        $user = [
            'id' => (int) $record['id'],
            'name' => $record['name'],
            'email' => $record['email'],
        ];
    }

    session_regenerate_id(true);
    $_SESSION['user_id'] = $user['id'];
    respond($action === 'register' ? 201 : 200, [
        'authenticated' => true,
        'user' => $user,
    ]);
} catch (PDOException $error) {
    error_log($error->getMessage());
    if (($error->errorInfo[1] ?? null) === 1062) {
        respond(409, ['message' => 'An account with this email already exists.']);
    }
    respond(500, ['message' => 'The authentication request could not be completed.']);
}
