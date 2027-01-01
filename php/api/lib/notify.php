<?php
/**
 * SOS alerting hook: the server side of "somebody actually gets told".
 *
 * notify_sos() does three things, all best-effort (never throws, never
 * fails the SOS create):
 *   1. Realtime: publish_event() to the ride topic, with the co-riders
 *      and every admin as personal-topic recipients. (There is no
 *      'admin' topic: lib/events.php + ws/server.php only allow
 *      public/ride/chat/user topics, and those files are not part of
 *      this change - personal user topics reach admins' apps today.)
 *   2. Email: emergency contacts that have an email address get the
 *      share link via mailer.php (no-op until MAIL_FROM is configured).
 *   3. Push/SMS: recorded as 'skipped' with a TODO - device_tokens exist
 *      but there is no FCM server key or SMS provider, and faking a
 *      send would be worse than saying so.
 *
 * Every attempt is logged to sos_notifications when that table exists.
 */
declare(strict_types=1);

require_once __DIR__ . '/../db.php';
require_once __DIR__ . '/events.php';
require_once __DIR__ . '/mailer.php';

function sos_notification_log(int $sosId, string $channel, ?string $recipient, string $status): void
{
    try {
        insert_row('sos_notifications', [
            'sos_id' => $sosId,
            'channel' => $channel,
            'recipient' => $recipient,
            'status' => $status,
        ]);
    } catch (Throwable) {
        // Pre-migration database: alerting still happened, just unlogged.
    }
}

/** Admin user ids (personal-topic recipients), capped. */
function sos_admin_ids(): array
{
    try {
        $rows = fetch_all(
            "SELECT id FROM users WHERE role = 'admin' AND is_suspended = 0 LIMIT 20"
        );
        return array_map(static fn (array $r): int => (int) $r['id'], $rows);
    } catch (Throwable) {
        return [];
    }
}

/**
 * Alert co-riders, admins and emergency contacts about a new SOS.
 *
 * @param array     $event      sos_events row
 * @param array     $owner      users row of the person who raised it
 * @param list<int> $coRiderIds other ride participants (poster/companions,
 *                              hail rider/driver), excluding the owner
 */
function notify_sos(array $event, array $owner, array $coRiderIds = []): void
{
    $sosId = (int) $event['id'];
    $rideId = $event['ride_status_id'] !== null ? (int) $event['ride_status_id'] : null;
    $recipients = array_values(array_unique(array_merge(
        array_map('intval', $coRiderIds),
        sos_admin_ids()
    )));
    $recipients = array_values(array_diff($recipients, [(int) $owner['id']]));

    // 1. Realtime. No share_token in the payload: it is a bearer link.
    $topic = $rideId !== null ? 'ride:' . $rideId : 'user:' . (int) $owner['id'];
    publish_event($topic, 'sos.created', [
        'sos_id' => (string) $sosId,
        'user_id' => (string) $owner['id'],
        'user_name' => $owner['name'],
        'ride_status_id' => $rideId !== null ? (string) $rideId : null,
        'message' => $event['message'] ?? '',
        'status' => $event['status'] ?? 'active',
        'created_at' => $event['created_at'] ?? null,
    ], $recipients);
    sos_notification_log($sosId, 'ws', $topic, 'sent');

    // 2. Emergency contacts by email (when an address is on file).
    // share.php lives under the API base; APP_API_URL wins when the
    // public site and API are on different bases.
    $base = defined('APP_API_URL') && is_string(APP_API_URL) && APP_API_URL !== ''
        ? rtrim(APP_API_URL, '/')
        : app_base_url();
    $share = $base !== ''
        ? $base . '/sos/share.php?token=' . urlencode((string) $event['share_token'])
        : 'Share token: ' . $event['share_token'];
    try {
        $contacts = fetch_all(
            'SELECT * FROM emergency_contacts WHERE user_id = ?',
            [(int) $owner['id']]
        );
    } catch (Throwable) {
        $contacts = [];
    }
    foreach ($contacts as $contact) {
        $email = trim((string) ($contact['email'] ?? ''));
        if ($email === '') {
            sos_notification_log($sosId, 'email', (string) ($contact['name'] ?? ''), 'skipped');
            continue;
        }
        $sent = send_mail(
            $email,
            'SOS alert from ' . $owner['name'],
            "Hi {$contact['name']},\n\n"
            . "{$owner['name']} raised an SOS alert in Safar"
            . (($event['message'] ?? '') !== '' ? ': ' . $event['message'] : '.')
            . "\n\nFollow their live trip here (link expires in 24 hours):\n"
            . $share . "\n\nIf you cannot reach them, please contact local emergency services.\n"
        );
        sos_notification_log($sosId, 'email', $email, $sent ? 'sent' : 'failed');
    }

    // 3. Push / SMS: not wired up, and we say so in the log.
    // TODO(sos-push): send FCM to device_tokens of $recipients once an
    // FCM server key exists in config; TODO(sos-sms): SMS/WhatsApp the
    // emergency contacts' phone numbers once a provider exists (see
    // otp.php for the provider seam). Do not mark these 'sent' until a
    // real dispatch happens.
    sos_notification_log($sosId, 'fcm', null, 'skipped');
    sos_notification_log($sosId, 'sms', null, 'skipped');
    error_log('SOS ' . $sosId . ' raised by user ' . $owner['id']
        . '; ws recipients=' . count($recipients) . ', push/sms not configured');
}

/** Tell the same audience the alert is over. Realtime only, best-effort. */
function notify_sos_resolved(array $event, array $coRiderIds = []): void
{
    $rideId = $event['ride_status_id'] !== null ? (int) $event['ride_status_id'] : null;
    $recipients = array_values(array_unique(array_merge(
        array_map('intval', $coRiderIds),
        sos_admin_ids(),
        [(int) $event['user_id']]
    )));
    $topic = $rideId !== null ? 'ride:' . $rideId : 'user:' . (int) $event['user_id'];
    publish_event($topic, 'sos.resolved', [
        'sos_id' => (string) $event['id'],
        'user_id' => (string) $event['user_id'],
        'ride_status_id' => $rideId !== null ? (string) $rideId : null,
        'status' => 'resolved',
    ], $recipients);
}

/**
 * Other participants of a ride: poster + accepted companions + hail
 * rider/driver when the ride came from a hail. Excludes $excludeId.
 *
 * @return list<int>
 */
function sos_co_rider_ids(?int $rideId, int $excludeId): array
{
    if ($rideId === null) {
        return [];
    }
    $ids = [];
    try {
        $ride = fetch_one('SELECT user_id FROM ride_statuses WHERE id = ?', [$rideId]);
        if ($ride !== null) {
            $ids[] = (int) $ride['user_id'];
        }
        foreach (fetch_all(
            "SELECT requester_id FROM ride_requests
             WHERE ride_status_id = ? AND status = 'accepted'",
            [$rideId]
        ) as $row) {
            $ids[] = (int) $row['requester_id'];
        }
        foreach (fetch_all(
            'SELECT rider_id, driver_id FROM hail_requests WHERE ride_status_id = ?',
            [$rideId]
        ) as $row) {
            $ids[] = (int) $row['rider_id'];
            if ($row['driver_id'] !== null) {
                $ids[] = (int) $row['driver_id'];
            }
        }
    } catch (Throwable $e) {
        error_log('sos_co_rider_ids failed: ' . $e->getMessage());
    }
    return array_values(array_diff(array_unique($ids), [$excludeId]));
}
