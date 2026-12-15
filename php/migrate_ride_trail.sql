-- Live trail storage for the in-app map (idempotent migration).
-- Apply with: mysql co_ride < php/migrate_ride_trail.sql

CREATE TABLE IF NOT EXISTS ride_location_points (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  ride_status_id INT UNSIGNED NOT NULL,
  user_id INT UNSIGNED NOT NULL,
  lat DECIMAL(10,7) NOT NULL,
  lng DECIMAL(10,7) NOT NULL,
  recorded_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_points_ride_user_time (ride_status_id, user_id, recorded_at),
  FOREIGN KEY (ride_status_id) REFERENCES ride_statuses(id) ON DELETE CASCADE,
  FOREIGN KEY (user_id) REFERENCES users(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
