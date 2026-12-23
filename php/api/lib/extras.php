<?php
/**
 * Money, driver, earnings and safety serializers + helpers, matching the
 * JSON shapes the Flutter app reads.
 */
declare(strict_types=1);

require_once __DIR__ . '/../db.php';

function payment_out(array $p): array
{
    return [
        'id' => (string) $p['id'],
        'ride_status_id' => $p['ride_status_id'] !== null ? (string) $p['ride_status_id'] : null,
        'payer_id' => (string) $p['payer_id'],
        'payee_id' => $p['payee_id'] !== null ? (string) $p['payee_id'] : null,
        'amount' => (float) $p['amount'],
        'commission' => (float) $p['commission'],
        'method' => $p['method'],
        'status' => $p['status'],
        'reference' => $p['reference'] ?? '',
        'created_at' => $p['created_at'],
    ];
}

function wallet_out(array $user, array $payments, float $commissionDue = 0): array
{
    return [
        'balance' => round((float) $user['wallet_balance'], 2),
        'currency' => CURRENCY,
        // 15% of every fare received is owed to the platform.
        'commission_due' => round($commissionDue, 2),
        'payments' => array_map('payment_out', $payments),
    ];
}

/** A withdrawal request waiting for (or decided by) an admin. */
function withdrawal_out(array $w, ?array $owner = null): array
{
    return [
        'id' => (string) $w['id'],
        'user_id' => (string) $w['user_id'],
        'user_name' => $owner['name'] ?? null,
        'user_email' => $owner['email'] ?? null,
        'amount' => round((float) $w['amount'], 2),
        'status' => $w['status'],
        'note' => $w['note'],
        'created_at' => $w['created_at'],
        'decided_at' => $w['decided_at'],
    ];
}

function fare_rule_out(array $rule): array
{
    return [
        'base_fare' => (float) $rule['base_fare'],
        'per_km' => (float) $rule['per_km'],
        'per_minute' => (float) $rule['per_minute'],
        'minimum_fare' => (float) $rule['minimum_fare'],
        'car_multiplier' => (float) $rule['car_multiplier'],
        'bike_multiplier' => (float) $rule['bike_multiplier'],
        'van_multiplier' => (float) $rule['van_multiplier'],
        'peak_multiplier' => (float) $rule['peak_multiplier'],
        'night_multiplier' => (float) $rule['night_multiplier'],
        'night_start_hour' => (int) $rule['night_start_hour'],
        'night_end_hour' => (int) $rule['night_end_hour'],
        'commission_percent' => (float) $rule['commission_percent'],
    ];
}

/** Net earnings for a driver (payee) from settled payments. */
function payment_stats(int $payeeId): array
{
    $rows = fetch_all(
        "SELECT * FROM payments WHERE payee_id = ? AND status = 'paid'",
        [$payeeId]
    );
    $dayStart = date('Y-m-d 00:00:00');
    $weekStart = date('Y-m-d 00:00:00', strtotime('monday this week'));
    $today = 0.0;
    $week = 0.0;
    $total = 0.0;
    $commission = 0.0;
    foreach ($rows as $p) {
        $net = (float) $p['amount'] - (float) $p['commission'];
        $created = (string) $p['created_at'];
        $total += $net;
        $commission += (float) $p['commission'];
        if ($created >= $dayStart) {
            $today += $net;
        }
        if ($created >= $weekStart) {
            $week += $net;
        }
    }
    return [
        'today' => $today,
        'week' => $week,
        'total' => $total,
        'trips' => count($rows),
        'commission' => $commission,
    ];
}

function driver_out(array $u): array
{
    $stats = payment_stats((int) $u['id']);
    return [
        'driver_status' => $u['driver_status'],
        'is_driver_verified' => (bool) (int) $u['is_driver_verified'],
        'vehicle_type' => $u['vehicle_type'] ?? 'car',
        'vehicle_model' => $u['vehicle_model'],
        'license_number' => $u['licence_number'],
        'id_document_url' => $u['id_doc_url'],
        'license_document_url' => $u['licence_doc_url'],
        'earnings_today' => round($stats['today'], 2),
        'earnings_week' => round($stats['week'], 2),
        'trips_completed' => $stats['trips'],
        'commission_paid' => round($stats['commission'], 2),
    ];
}

function earnings_out(array $u): array
{
    $stats = payment_stats((int) $u['id']);
    $recent = fetch_all(
        "SELECT * FROM payments WHERE payee_id = ? AND status = 'paid'
         ORDER BY created_at DESC LIMIT 20",
        [(int) $u['id']]
    );
    return [
        'today' => round($stats['today'], 2),
        'week' => round($stats['week'], 2),
        'total' => round($stats['total'], 2),
        'trips_completed' => $stats['trips'],
        'commission_paid' => round($stats['commission'], 2),
        'currency' => CURRENCY,
        'recent' => array_map('payment_out', $recent),
    ];
}

function sos_out(array $e): array
{
    return [
        'id' => (string) $e['id'],
        'user_id' => (string) $e['user_id'],
        'ride_status_id' => $e['ride_status_id'] !== null ? (string) $e['ride_status_id'] : null,
        'message' => $e['message'] ?? '',
        'share_token' => $e['share_token'],
        'status' => $e['status'],
        'last_lat' => $e['last_lat'] !== null ? (float) $e['last_lat'] : null,
        'last_lng' => $e['last_lng'] !== null ? (float) $e['last_lng'] : null,
        'created_at' => $e['created_at'],
    ];
}

/** Public view of a shared SOS trip: progress only, no account details. */
function trip_share_out(array $e, ?array $owner, ?array $ride): array
{
    return [
        'share_token' => $e['share_token'],
        'user_name' => $owner['name'] ?? 'Traveller',
        'origin_text' => $ride['origin_text'] ?? null,
        'destination_text' => $ride['destination_text'] ?? null,
        'departure_time' => $ride['departure_time'] ?? null,
        'status' => $e['status'],
        'last_lat' => $e['last_lat'] !== null ? (float) $e['last_lat'] : null,
        'last_lng' => $e['last_lng'] !== null ? (float) $e['last_lng'] : null,
        'updated_at' => $e['created_at'],
    ];
}
