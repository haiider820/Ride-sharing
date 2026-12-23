-- Per-seat companion bookings (idempotent migration).
-- Apply with: mysql co_ride < php/migrate_request_seats.sql

ALTER TABLE ride_requests
  ADD COLUMN seats TINYINT UNSIGNED NOT NULL DEFAULT 1 AFTER offer_fare;
