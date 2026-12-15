<?php
/** Apply to drive with vehicle + licence details (reviewed by an admin). */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('POST');

$user = require_auth();
$body = request_body();

$vehicleType = (string) ($body['vehicle_type'] ?? 'car');
if (!in_array($vehicleType, ['car', 'bike', 'van'], true)) {
    json_error('validation', 'Invalid vehicle type.', 422);
}
$model = trim((string) ($body['vehicle_model'] ?? ''));
$licence = trim((string) ($body['license_number'] ?? ''));
if (mb_strlen($model) < 2 || mb_strlen($model) > 80) {
    json_error('validation', 'Enter the vehicle details (2-80 characters).', 422);
}
if (mb_strlen($licence) < 2 || mb_strlen($licence) > 80) {
    json_error('validation', 'Enter the licence details (2-80 characters).', 422);
}
$idDoc = trim((string) ($body['id_document_url'] ?? ''));
$licenceDoc = trim((string) ($body['license_document_url'] ?? ''));
foreach ([$idDoc, $licenceDoc] as $doc) {
    if (strlen($doc) > 500) {
        json_error('validation', 'Document URL is too long.', 422);
    }
}

update_row('users', (int) $user['id'], [
    'vehicle_type' => $vehicleType,
    'vehicle_model' => $model,
    'licence_number' => $licence,
    'id_doc_url' => $idDoc !== '' ? $idDoc : null,
    'licence_doc_url' => $licenceDoc !== '' ? $licenceDoc : null,
    'driver_status' => 'pending',
]);
$user = fetch_one('SELECT * FROM users WHERE id = ?', [(int) $user['id']]);
json_success(driver_out($user));
