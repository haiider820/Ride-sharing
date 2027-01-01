<?php
/**
 * Append-only wallet ledger (see php/migrate_money_ledger.sql).
 *
 * users.wallet_balance stays the cached, spendable balance; every change
 * to it made by the money endpoints also writes one wallet_ledger row in
 * the SAME transaction, so "where did this balance come from?" is always
 * answerable. Amounts are signed integer paisa (Rs 1 = 100 paisa) to keep
 * float rounding out of the audit trail.
 *
 * amount_paisa is the delta to users.wallet_balance, and
 * balance_after_paisa is wallet_balance right after that delta, with ONE
 * documented exception: type 'commission_due' records a liability the
 * driver owes the platform on a cash fare (no wallet money moved, the
 * driver kept the physical cash), so its amount is negative while
 * balance_after_paisa is the unchanged balance. Reconciliation rule:
 * SUM(amount_paisa) over all types except 'commission_due' equals the
 * change in wallet_balance since the ledger started.
 *
 * Types in use:
 *   wallet_payment_debit   payer pays a fare from the wallet (-amount)
 *   wallet_payment_credit  payee receives fare minus commission (+net)
 *   commission_due         cash fare: commission owed to platform (-comm)
 *   withdrawal_hold        withdrawal requested: balance -> held (-amount)
 *   withdrawal_release     withdrawal rejected: held -> balance (+amount)
 *   withdrawal_payout      withdrawal approved: held leaves the platform
 *                          (0 when the money was held at request time;
 *                          -amount for legacy requests filed before holds)
 *   admin_adjustment       admin wallet_balance / wallet_delta edit (+/-)
 *
 * This file is required explicitly by the money endpoints; it is not in
 * bootstrap.php, so hot read paths pay nothing for it.
 */
declare(strict_types=1);

require_once __DIR__ . '/../db.php';

/** Rupees (DECIMAL/float from the DB or request) to integer paisa. */
function rupees_to_paisa(float|string $rupees): int
{
    return (int) round((float) $rupees * 100);
}

/** Integer paisa back to a rounded rupee float for JSON/DECIMAL columns. */
function paisa_to_rupees(int $paisa): float
{
    return round($paisa / 100, 2);
}

/**
 * Append one ledger row. Must be called inside the caller's transaction,
 * after the balance update it describes, with the post-update balance.
 * $refType/$refId point at the source row ('payment', 'withdrawal', ...);
 * $actorId is who caused it (payer, admin, ...) or null for system rows.
 */
function ledger_record(
    PDO $pdo,
    int $userId,
    string $type,
    int $amountPaisa,
    int $balanceAfterPaisa,
    ?string $refType = null,
    ?int $refId = null,
    ?int $actorId = null
): int {
    $stmt = $pdo->prepare(
        'INSERT INTO wallet_ledger
            (user_id, type, amount_paisa, balance_after_paisa,
             ref_type, ref_id, actor_id)
         VALUES (?, ?, ?, ?, ?, ?, ?)'
    );
    $stmt->execute([
        $userId,
        $type,
        $amountPaisa,
        $balanceAfterPaisa,
        $refType,
        $refId,
        $actorId,
    ]);
    return (int) $pdo->lastInsertId();
}
