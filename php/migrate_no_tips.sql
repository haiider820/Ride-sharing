-- Tips are gone from the product (idempotent migration).
-- Apply with: mysql co_ride < php/migrate_no_tips.sql

ALTER TABLE payments DROP COLUMN tip;
