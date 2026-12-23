-- Late opt-out counter on profiles (idempotent migration).
-- Apply with: mysql co_ride < php/migrate_late_cancels.sql

ALTER TABLE users ADD COLUMN late_cancels INT UNSIGNED NOT NULL DEFAULT 0;
