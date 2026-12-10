<?php
declare(strict_types=1);

function getDbConnection(): PDO
{
    $host = getenv('CHOLAPP_DB_HOST') ?: 'localhost';
    $port = getenv('CHOLAPP_DB_PORT') ?: '3306';
    $name = getenv('CHOLAPP_DB_NAME') ?: 'nuestr71_cholapp_db';
    $user = getenv('CHOLAPP_DB_USER') ?: 'nuestr71_chol_admin';
    $pass = getenv('CHOLAPP_DB_PASS') ?: 'chol_passwd';

    $dsn = sprintf(
        'mysql:host=%s;port=%s;dbname=%s;charset=utf8mb4',
        $host,
        $port,
        $name
    );

    return new PDO($dsn, $user, $pass, [
        PDO::ATTR_ERRMODE            => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        PDO::ATTR_EMULATE_PREPARES   => false,
    ]);
}
