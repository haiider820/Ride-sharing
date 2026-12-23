<?php
/** Remove one of my emergency contacts. */
declare(strict_types=1);

require_once dirname(__DIR__) . '/lib/bootstrap.php';

require_method('DELETE');

$user = require_auth();
$id = query_id();
$contact = fetch_one('SELECT * FROM emergency_contacts WHERE id = ?', [$id]);
if ($contact === null) {
    json_error('not_found', 'Contact not found.', 404);
}
if ((int) $contact['user_id'] !== (int) $user['id']) {
    json_error('forbidden', 'Not your contact.', 403);
}
q('DELETE FROM emergency_contacts WHERE id = ?', [$id]);
json_success(['message' => 'Contact removed.']);
