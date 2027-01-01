<?php
/**
 * PDO connection (MySQL) plus small query helpers.
 *
 * Every query in the API goes through prepared statements with bound
 * parameters; table and column names are code constants, never input.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/config.php';

// Pakistan Standard Time everywhere: PHP and the MySQL session both use
// PKT so stored/displayed times are local DB time, never UTC.
date_default_timezone_set('Asia/Karachi');

function db(): PDO
{
    static $pdo = null;
    if ($pdo === null) {
        $dsn = 'mysql:host=' . DB_HOST . (defined('DB_PORT') ? ';port=' . (int) DB_PORT : '')
            . ';dbname=' . DB_NAME . ';charset=utf8mb4';
        $pdo = new PDO($dsn, DB_USER, DB_PASS, [
            PDO::ATTR_ERRMODE            => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
            PDO::ATTR_EMULATE_PREPARES   => false,
        ]);
        // No DST in Pakistan: a fixed +05:00 offset is exact.
        $pdo->exec("SET time_zone = '+05:00'");
    }
    return $pdo;
}

/** Prepare and execute a statement with bound parameters. */
function q(string $sql, array $params = []): PDOStatement
{
    $stmt = db()->prepare($sql);
    $stmt->execute($params);
    return $stmt;
}

function fetch_one(string $sql, array $params = []): ?array
{
    $row = q($sql, $params)->fetch();
    return $row === false ? null : $row;
}

function fetch_all(string $sql, array $params = []): array
{
    return q($sql, $params)->fetchAll();
}

/** First column of the first row, or null. */
function fetch_val(string $sql, array $params = [])
{
    $value = q($sql, $params)->fetchColumn();
    return $value === false ? null : $value;
}

/** Insert a row and return its auto-increment id. Values are always bound. */
function insert_row(string $table, array $data): int
{
    $columns = array_keys($data);
    $sql = 'INSERT INTO ' . $table
        . ' (' . implode(', ', $columns) . ')'
        . ' VALUES (' . implode(', ', array_fill(0, count($columns), '?')) . ')';
    q($sql, array_values($data));
    return (int) db()->lastInsertId();
}

function update_row(string $table, int $id, array $data): void
{
    $sets = implode(', ', array_map(fn (string $c): string => "$c = ?", array_keys($data)));
    $params = array_values($data);
    $params[] = $id;
    q("UPDATE $table SET $sets WHERE id = ?", $params);
}
