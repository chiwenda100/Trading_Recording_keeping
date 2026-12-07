<?php
declare(strict_types=1);

function database(): PDO
{
    $host = getenv('TRADING_DB_HOST') ?: '127.0.0.1';
    $name = getenv('TRADING_DB_NAME') ?: 'trading_management';
    $user = getenv('TRADING_DB_USER') ?: 'root';
    $password = getenv('TRADING_DB_PASSWORD') ?: '';

    return new PDO(
        "mysql:host={$host};dbname={$name};charset=utf8mb4",
        $user,
        $password,
        [
            PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
            PDO::ATTR_EMULATE_PREPARES => false,
        ],
    );
}
