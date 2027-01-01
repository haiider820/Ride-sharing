-- Money integrity: append-only wallet ledger, withdrawal holds, payment
-- idempotency (idempotent migration; safe to run more than once).
-- Apply with: mysql co_ride < php/migrate_money_ledger.sql
--
-- MUST be applied before deploying the matching API code
-- (payments/create.php, wallet/withdraw.php, admin/withdrawals.php,
-- admin/users.php read/write these columns). Existing pending
-- withdrawal_requests keep hold_applied = 0, so admin approval still
-- debits wallet_balance for them exactly as before; only requests filed
-- after this migration move money into wallet_held up front.
--
-- Column/index adds are guarded through information_schema because
-- ADD COLUMN IF NOT EXISTS is MariaDB-only syntax (not MySQL 8).

CREATE TABLE IF NOT EXISTS wallet_ledger (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  type VARCHAR(40) NOT NULL,
  amount_paisa BIGINT NOT NULL,
  balance_after_paisa BIGINT NOT NULL,
  ref_type VARCHAR(40) NULL,
  ref_id BIGINT UNSIGNED NULL,
  actor_id INT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(id),
  INDEX idx_ledger_user_created (user_id, created_at),
  INDEX idx_ledger_ref (ref_type, ref_id),
  INDEX idx_ledger_type_created (type, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- users.wallet_held: rupees moved out of the spendable balance while a
-- withdrawal request waits for an admin (released on reject, paid out on
-- approve). Spendable balance is wallet_balance alone.
SET @has_col = (SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'users'
    AND COLUMN_NAME = 'wallet_held');
SET @sql = IF(@has_col = 0,
  'ALTER TABLE users ADD COLUMN wallet_held DECIMAL(10,2) NOT NULL DEFAULT 0.00 AFTER wallet_balance',
  'SELECT 1');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

-- payments.idempotency_key: client-supplied key so a retried payment tap
-- returns the original payment instead of paying twice. Unique per payer
-- (two different users may reuse the same key string); NULLs never clash,
-- so keyless legacy payments are unaffected.
SET @has_col = (SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'payments'
    AND COLUMN_NAME = 'idempotency_key');
SET @sql = IF(@has_col = 0,
  'ALTER TABLE payments ADD COLUMN idempotency_key VARCHAR(128) NULL, ADD UNIQUE KEY uq_payments_payer_idempotency (payer_id, idempotency_key)',
  'SELECT 1');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

-- One-paid-payment-per-(ride, payer) lookups on the payment path.
SET @has_idx = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'payments'
    AND INDEX_NAME = 'idx_pay_ride_payer_status');
SET @sql = IF(@has_idx = 0,
  'ALTER TABLE payments ADD INDEX idx_pay_ride_payer_status (ride_status_id, payer_id, status)',
  'SELECT 1');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

-- withdrawal_requests.hold_applied: 1 when wallet_held already carries
-- this request's amount (filed after this migration).
SET @has_col = (SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'withdrawal_requests'
    AND COLUMN_NAME = 'hold_applied');
SET @sql = IF(@has_col = 0,
  'ALTER TABLE withdrawal_requests ADD COLUMN hold_applied TINYINT(1) NOT NULL DEFAULT 0',
  'SELECT 1');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

-- Licence lookup for the duplicate-licence check in driver/apply.php.
-- Deliberately NOT unique: existing data may already contain duplicates
-- and this migration must not fail on them. Uniqueness is enforced in
-- code (normalised comparison); clean duplicates first if a unique index
-- is wanted later:
--   SELECT licence_number, COUNT(*) c FROM users
--   WHERE licence_number IS NOT NULL AND licence_number <> ''
--   GROUP BY licence_number HAVING c > 1;
SET @has_idx = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'users'
    AND INDEX_NAME = 'idx_users_licence_number');
SET @sql = IF(@has_idx = 0,
  'ALTER TABLE users ADD INDEX idx_users_licence_number (licence_number)',
  'SELECT 1');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

-- Per-user upload quota count in photos/upload.php (cold path).
SET @has_idx = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'files'
    AND INDEX_NAME = 'idx_files_owner_created');
SET @sql = IF(@has_idx = 0,
  'ALTER TABLE files ADD INDEX idx_files_owner_created (owner_id, created_at)',
  'SELECT 1');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;
