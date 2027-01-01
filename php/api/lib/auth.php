<?php
/**
 * Authentication and authorisation helpers shared by every endpoint.
 *
 * Tokens are bearer JWTs ({user_id, role, exp}); every request re-loads the
 * user from MySQL, so a suspension or role change applies immediately.
 */
declare(strict_types=1);

require_once __DIR__ . '/response.php';
require_once __DIR__ . '/jwt.php';
require_once __DIR__ . '/../db.php';

/** Bearer token from the Authorization header, or null. */
function bearer_token(): ?string
{
    $header = $_SERVER['HTTP_AUTHORIZATION']
        ?? $_SERVER['REDIRECT_HTTP_AUTHORIZATION']
        ?? '';
    // Apache under mod_php does not always populate HTTP_AUTHORIZATION,
    // but getallheaders() still carries it.
    if ($header === '' && function_exists('getallheaders')) {
        foreach (getallheaders() as $name => $value) {
            if (strcasecmp((string) $name, 'Authorization') === 0) {
                $header = (string) $value;
                break;
            }
        }
    }
    if (preg_match('/^Bearer\s+(.+)$/i', trim((string) $header), $m) === 1) {
        return trim($m[1]);
    }
    return null;
}

/** The signed-in user row, or null. Resolved once per request. */
function current_user(): ?array
{
    static $resolved = false;
    static $user = null;
    if ($resolved) {
        return $user;
    }
    $resolved = true;
    $token = bearer_token();
    if ($token === null) {
        return $user = null;
    }
    $payload = jwt_decode($token, JWT_SECRET);
    $userId = $payload['user_id'] ?? null;
    if ($userId === null) {
        return $user = null;
    }
    return $user = fetch_one('SELECT * FROM users WHERE id = ?', [(int) $userId]);
}

function require_auth(): array
{
    $user = current_user();
    if ($user === null) {
        json_error('unauthorized', 'Sign in required.', 401);
    }
    if ((int) $user['is_suspended'] === 1) {
        json_error('suspended', 'This account is suspended. Contact support.', 403);
    }
    return $user;
}

function require_admin(): array
{
    $user = require_auth();
    if ($user['role'] !== 'admin') {
        json_error('forbidden', 'Admin access required.', 403);
    }
    return $user;
}

function profile_complete(array $user): bool
{
    return trim((string) $user['name']) !== ''
        && trim((string) ($user['city'] ?? '')) !== '';
}

/** Access + refresh tokens for a signed-in user, plus the user JSON. */
function issue_tokens(array $user): array
{
    $access = jwt_encode([
        'user_id' => (int) $user['id'],
        'role' => $user['role'],
        'iat' => time(),
        'exp' => time() + ACCESS_TTL,
    ], JWT_SECRET);
    $refresh = bin2hex(random_bytes(32));
    insert_row('refresh_tokens', [
        'user_id' => $user['id'],
        'token_hash' => hash('sha256', $refresh),
        'expires_at' => date('Y-m-d H:i:s', time() + REFRESH_TTL),
    ]);
    return [
        'access_token' => $access,
        'refresh_token' => $refresh,
        'token_type' => 'bearer',
        'user' => public_user($user, $user),
    ];
}

/** The profile gate: posting and requesting need a complete profile. */
function require_complete_profile(array $user): void
{
    if (!profile_complete($user)) {
        json_error(
            'require_profile_complete',
            'Complete your profile (name and city) first.',
            403
        );
    }
}

/**
 * JSON shape of a user. Private fields - email, gender, wallet balance,
 * licence/documents - are only visible to the owner (self view: auth/me,
 * login, profile) or an admin view. Everyone else (feed posters,
 * requesters, bidders, reviewers, users/get) gets the same keys with
 * null/0 values, so existing app parsing never breaks: Dart reads
 * gender as String? and wallet_balance as num? ?? 0.
 */
function public_user(array $u, ?array $viewer = null, bool $adminView = false): array{
    $isSelf = $viewer !== null && (int) $viewer['id'] === (int) $u['id'];
    $isPrivate = $isSelf || $adminView;
    $count = (int) $u['rating_count'];
    return [
        'id' => (string) $u['id'],
        'name' => $u['name'],
        'photo_url' => $u['photo_url'],
        'phone' => null,
        'email' => $isPrivate ? $u['email'] : null,
        'city' => $u['city'],
        'bio' => $u['bio'],
        'gender' => $isPrivate ? ($u['gender'] ?? null) : null,
        'is_verified' => (bool) (int) $u['is_verified'],
        'is_profile_complete' => profile_complete($u),
        'rating' => $count > 0 ? round((int) $u['rating_sum'] / $count, 2) : 0.0,
        'rating_count' => $count,
        'trip_count' => (int) $u['trip_count'],
        'role' => $u['role'],
        'is_suspended' => (bool) (int) $u['is_suspended'],
        'is_driver_verified' => (bool) (int) $u['is_driver_verified'],
        'driver_status' => $u['driver_status'],
        // Last-minute opt-outs stay on the public profile: other drivers
        // deserve to know before accepting the person.
        'late_cancels' => (int) ($u['late_cancels'] ?? 0),
        'vehicle_type' => $u['vehicle_type'] ?? 'car',
        'vehicle_model' => $u['vehicle_model'],
        // Documents are private: only the owner and an admin view get them.
        'license_number' => $isPrivate ? ($u['licence_number'] ?? null) : null,
        'id_document_url' => $isPrivate ? ($u['id_doc_url'] ?? null) : null,
        'license_document_url' => $isPrivate ? ($u['licence_doc_url'] ?? null) : null,
        'wallet_balance' => $isPrivate ? (float) $u['wallet_balance'] : 0.0,
        'created_at' => $u['created_at'],
    ];
}

/** The owner's own view of their account (wallet, gender, documents). */
function private_user(array $u): array
{
    return public_user($u, $u);
}
