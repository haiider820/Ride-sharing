<?php
/**
 * Uniform JSON envelope for every API response:
 *
 *   {"ok": true,  "data": ...}
 *   {"ok": false, "error": "code", "message": "..."}
 *
 * Helpers exit after writing, so an endpoint can never continue after an
 * error was sent.
 */
declare(strict_types=1);

function json_out(array $payload, int $status = 200): never
{
    http_response_code($status);
    header('Content-Type: application/json; charset=utf-8');
    header('X-Content-Type-Options: nosniff');
    echo json_encode($payload, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    exit;
}

function json_success(mixed $data = null, int $status = 200): never
{
    json_out(['ok' => true, 'data' => $data], $status);
}

function json_error(string $code, string $message = '', int $status = 400): never
{
    json_out(['ok' => false, 'error' => $code, 'message' => $message], $status);
}

/** Decoded JSON request body (form fields for form posts). */
function request_body(): array
{
    $raw = file_get_contents('php://input');
    if ($raw === false || $raw === '') {
        return $_POST;
    }
    $data = json_decode($raw, true);
    return is_array($data) ? $data : [];
}

function require_method(string $method): void
{
    if (($_SERVER['REQUEST_METHOD'] ?? 'GET') !== $method) {
        header('Allow: ' . $method);
        json_error('method_not_allowed', 'Use ' . $method . '.', 405);
    }
}

/** A required, non-empty string field, trimmed. */
function input_str(array $body, string $key, string $label = ''): string
{
    $value = $body[$key] ?? null;
    if (!is_string($value) || trim($value) === '') {
        $name = $label !== '' ? $label : ucfirst(str_replace('_', ' ', $key));
        json_error('validation', $name . ' is required.', 422);
    }
    return trim($value);
}
