-- Driver mode + ride-now bidding (migration).
-- Apply with: mysql co_ride < php/migrate_hail.sql

CREATE TABLE IF NOT EXISTS driver_presence (
  user_id INT UNSIGNED PRIMARY KEY,
  lat DECIMAL(10,7) NOT NULL,
  lng DECIMAL(10,7) NOT NULL,
  vehicle_type ENUM('car','bike','van') NOT NULL DEFAULT 'car',
  seats_available TINYINT UNSIGNED NOT NULL DEFAULT 1,
  is_online TINYINT(1) NOT NULL DEFAULT 1,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS hail_requests (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  rider_id INT UNSIGNED NOT NULL,
  origin_text VARCHAR(255) NOT NULL,
  origin_lat DECIMAL(10,7) NULL,
  origin_lng DECIMAL(10,7) NULL,
  destination_text VARCHAR(255) NOT NULL,
  destination_lat DECIMAL(10,7) NULL,
  destination_lng DECIMAL(10,7) NULL,
  seats TINYINT UNSIGNED NOT NULL DEFAULT 1,
  offered_fare DECIMAL(10,2) NULL,
  trip_type ENUM('one_way','two_way') NOT NULL DEFAULT 'one_way',
  status ENUM('searching','matched','cancelled','expired') NOT NULL DEFAULT 'searching',
  driver_id INT UNSIGNED NULL,
  accepted_fare DECIMAL(10,2) NULL,
  ride_status_id INT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  expires_at DATETIME NOT NULL,
  FOREIGN KEY (rider_id) REFERENCES users(id) ON DELETE CASCADE,
  INDEX idx_hail_status (status, expires_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS hail_bids (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  hail_id INT UNSIGNED NOT NULL,
  driver_id INT UNSIGNED NOT NULL,
  fare DECIMAL(10,2) NULL,
  message VARCHAR(200) NULL,
  status ENUM('offered','accepted','declined','withdrawn') NOT NULL DEFAULT 'offered',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uq_hail_bid (hail_id, driver_id),
  FOREIGN KEY (hail_id) REFERENCES hail_requests(id) ON DELETE CASCADE,
  FOREIGN KEY (driver_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
