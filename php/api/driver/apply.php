<?php
/**
 * Apply to drive with vehicle + licence details (reviewed by an admin).
 *
 * Verification is only as good as its inputs:
 *   - Both documents are required and must be the applicant's OWN
 *     uploads (photos/upload.php returns /photos/get.php?id=N and also
 *     stamps the user row, so a doc uploaded moments earlier counts
 *     even if the client omits the URL). Arbitrary external URLs and
 *     other users' document ids are rejected.
 *   - The licence number must look like one and must not already belong
 *     to another account (normalised: case/spaces/dashes ignored).
 *   - Re-applying clears is_driver_verified: a changed application goes
 *     back through admin review before ride-now access returns.
 */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$body = request_body();
$userId = (int) $user['id'];

$vehicleType = (string) ($body['vehicle_type'] ?? 'car');
if (!in_array($vehicleType, ['car', 'bike', 'van'], true)) {
    json_error('validation', 'Invalid vehicle type.', 422);
}
$model = trim((string) ($body['vehicle_model'] ?? ''));
$licence = trim((string) ($body['license_number'] ?? ''));
if (mb_strlen($model) < 2 || mb_strlen($model) > 80) {
    json_error('validation', 'Enter the vehicle details (2-80 characters).', 422);
}
// Pakistani licence numbers are alphanumeric with dashes/spaces (e.g.
// LHR-123, ICT-2019-123456). Require at least one letter or digit run
// of real length; reject punctuation-only or absurd values.
$licenceNorm = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', $licence) ?? '');
if (mb_strlen($licence) < 4 || mb_strlen($licence) > 50
    || strlen($licenceNorm) < 4
    || preg_match('/^[A-Za-z0-9][A-Za-z0-9 \-]*$/', $licence) !== 1) {
    json_error('validation', 'Enter a valid licence number.', 422);
}
$duplicate = fetch_one(
    "SELECT id FROM users
     WHERE id <> ? AND licence_number IS NOT NULL AND licence_number <> ''
       AND UPPER(REPLACE(REPLACE(REPLACE(REPLACE(licence_number, '-', ''), ' ', ''), '.', ''), '_', '')) = ?
     LIMIT 1",
    [$userId, $licenceNorm]
);
if ($duplicate !== null) {
    json_error(
        'validation',
        'This licence number is already registered to another account.',
        409
    );
}

/**
 * Resolve one required document to the applicant's own upload of the
 * right kind, or fail with a clear message. Accepts the URL the upload
 * endpoint returned; falls back to the URL already stamped on the user
 * row by that upload.
 */
$ownDocument = function (string $url, string $kind, string $label) use ($userId): string {
    if (preg_match('#^/photos/get\.php\?id=(\d+)$#', $url, $m) !== 1) {
        json_error(
            'validation',
            "Upload your $label document in the app first.",
            422
        );
    }
    $file = fetch_one(
        'SELECT id FROM files WHERE id = ? AND owner_id = ? AND kind = ?',
        [(int) $m[1], $userId, $kind]
    );
    if ($file === null) {
        json_error(
            'validation',
            "Upload your $label document in the app first.",
            422
        );
    }
    return '/photos/get.php?id=' . (int) $m[1];
};

$idDoc = trim((string) ($body['id_document_url'] ?? ''));
if ($idDoc === '') {
    $idDoc = trim((string) ($user['id_doc_url'] ?? ''));
}
$licenceDoc = trim((string) ($body['license_document_url'] ?? ''));
if ($licenceDoc === '') {
    $licenceDoc = trim((string) ($user['licence_doc_url'] ?? ''));
}
$idDoc = $ownDocument($idDoc, 'driver_id', 'ID');
$licenceDoc = $ownDocument($licenceDoc, 'driver_licence', 'licence');

update_row('users', $userId, [
    'vehicle_type' => $vehicleType,
    'vehicle_model' => $model,
    'licence_number' => $licence,
    'id_doc_url' => $idDoc,
    'licence_doc_url' => $licenceDoc,
    'driver_status' => 'pending',
    // A fresh application is unverified until an admin approves it,
    // even if a previous application was approved.
    'is_driver_verified' => 0,
]);
$user = fetch_one('SELECT * FROM users WHERE id = ?', [$userId]);
json_success(driver_out($user));
