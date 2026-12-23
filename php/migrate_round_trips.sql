-- One-way / round-trip rides (migration).
-- Apply with: mysql co_ride < php/migrate_round_trips.sql

ALTER TABLE ride_statuses
  ADD COLUMN return_time DATETIME NULL AFTER departure_time,
  ADD COLUMN trip_type ENUM('one_way','two_way') NOT NULL DEFAULT 'one_way' AFTER return_time;
