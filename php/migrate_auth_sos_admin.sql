-- Auth hardening + SOS alerting + admin 2FA/audit (migration, run once).
-- Apply with: mysql co_ride < php/migrate_auth_sos_admin.sql
--
-- Covers: refresh-token families (reuse detection), password-reset and
-- email-verification tokens, SOS share-link expiry + notification log,
-- emergency-contact email, admin TOTP columns and the admin audit log.
-- NOTE for fresh installs: fold these into schema.sql as well; schema.sql
-- is owned by another change, so it is intentionally not edited here.

-- Refresh-token families: a rotated-out token stays on record (rotated_at
-- set) so presenting it again can be treated as theft and revoke the family.
ALTER TABLE refresh_tokens
  ADD COLUMN family_id VARCHAR(36) NULL,
  ADD COLUMN rotated_at DATETIME NULL,
  ADD COLUMN replaced_by_id INT UNSIGNED NULL,
  ADD INDEX idx_refresh_family (family_id);

-- Single-use, hashed, expiring tokens for password reset / email verify.
CREATE TABLE IF NOT EXISTS auth_tokens (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  purpose ENUM('password_reset', 'email_verify') NOT NULL,
  token_hash CHAR(64) NOT NULL UNIQUE,
  expires_at DATETIME NOT NULL,
  used_at DATETIME NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  INDEX idx_auth_tokens_user (user_id, purpose)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- When the address was verified (users.is_verified remains the flag the
-- app reads; this is the timestamp behind it).
ALTER TABLE users
  ADD COLUMN email_verified_at DATETIME NULL,
  ADD COLUMN admin_totp_secret VARCHAR(64) NULL,
  ADD COLUMN admin_totp_enabled TINYINT(1) NOT NULL DEFAULT 0;

-- SOS share links expire; existing rows get created_at + 24h, so links
-- minted before this migration stop working instead of living forever.
ALTER TABLE sos_events
  ADD COLUMN share_expires_at DATETIME NULL;
UPDATE sos_events
  SET share_expires_at = DATE_ADD(created_at, INTERVAL 24 HOUR)
  WHERE share_expires_at IS NULL;

-- What notify_sos() actually did per channel (sent / skipped / failed),
-- so "SOS alerts nobody" can never silently come back.
CREATE TABLE IF NOT EXISTS sos_notifications (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  sos_id INT UNSIGNED NOT NULL,
  channel ENUM('ws', 'email', 'fcm', 'sms') NOT NULL,
  recipient VARCHAR(190) NULL,
  status ENUM('sent', 'skipped', 'failed') NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (sos_id) REFERENCES sos_events(id) ON DELETE CASCADE,
  INDEX idx_sos_notif_sos (sos_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Emergency contacts were phone-only; email lets the server alert them
-- today (SMS/WhatsApp needs a provider - see api/lib/otp.php / notify.php).
ALTER TABLE emergency_contacts
  ADD COLUMN email VARCHAR(190) NULL;

-- Admin audit trail (web console + admin API actions + login events).
CREATE TABLE IF NOT EXISTS admin_audit_log (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  admin_id INT UNSIGNED NULL,
  action VARCHAR(80) NOT NULL,
  target_type VARCHAR(40) NULL,
  target_id VARCHAR(40) NULL,
  details VARCHAR(500) NULL,
  ip VARCHAR(45) NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_audit_admin (admin_id, created_at),
  INDEX idx_audit_action (action, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
