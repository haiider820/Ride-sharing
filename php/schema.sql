-- CO-Ride MySQL schema (plain PHP backend).
-- Run once on a fresh database: mysql co_ride < schema.sql
-- Idempotent per table (CREATE TABLE IF NOT EXISTS); never drops data.

CREATE TABLE IF NOT EXISTS users (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  name VARCHAR(100) NOT NULL,
  email VARCHAR(190) NOT NULL UNIQUE,
  password_hash VARCHAR(255) NOT NULL,
  city VARCHAR(100) NULL,
  photo_url VARCHAR(255) NULL,
  bio VARCHAR(500) NULL,
  gender ENUM('male','female','other') NULL,
  gender_preference ENUM('any','womenOnly','menOnly') NOT NULL DEFAULT 'any',
  role ENUM('user','admin') NOT NULL DEFAULT 'user',
  is_verified TINYINT(1) NOT NULL DEFAULT 0,
  is_suspended TINYINT(1) NOT NULL DEFAULT 0,
  driver_status ENUM('none','pending','approved','rejected') NOT NULL DEFAULT 'none',
  is_driver_verified TINYINT(1) NOT NULL DEFAULT 0,
  late_cancels INT UNSIGNED NOT NULL DEFAULT 0,
  vehicle_type ENUM('car','bike','van') NULL,
  vehicle_model VARCHAR(100) NULL,
  licence_number VARCHAR(50) NULL,
  id_doc_url VARCHAR(500) NULL,
  licence_doc_url VARCHAR(500) NULL,
  wallet_balance DECIMAL(10,2) NOT NULL DEFAULT 0.00,
  wallet_held DECIMAL(10,2) NOT NULL DEFAULT 0.00,
  email_verified_at DATETIME NULL,
  admin_totp_secret VARCHAR(64) NULL,
  admin_totp_enabled TINYINT(1) NOT NULL DEFAULT 0,
  rating_sum INT UNSIGNED NOT NULL DEFAULT 0,
  rating_count INT UNSIGNED NOT NULL DEFAULT 0,
  trip_count INT UNSIGNED NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS ride_statuses (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  origin_text VARCHAR(255) NOT NULL,
  origin_lat DECIMAL(10,7) NULL,
  origin_lng DECIMAL(10,7) NULL,
  destination_text VARCHAR(255) NOT NULL,
  destination_lat DECIMAL(10,7) NULL,
  destination_lng DECIMAL(10,7) NULL,
  departure_time DATETIME NOT NULL,
  return_time DATETIME NULL,
  trip_type ENUM('one_way','two_way') NOT NULL DEFAULT 'one_way',
  notes VARCHAR(500) NULL,
  companion_limit TINYINT UNSIGNED NOT NULL DEFAULT 1,
  companions_accepted TINYINT UNSIGNED NOT NULL DEFAULT 0,
  gender_preference ENUM('any','womenOnly','menOnly') NOT NULL DEFAULT 'any',
  accepts_package TINYINT(1) NOT NULL DEFAULT 0,
  package_terms VARCHAR(200) NOT NULL DEFAULT '',
  has_vehicle TINYINT(1) NOT NULL DEFAULT 0,
  vehicle_details VARCHAR(100) NULL,
  fare_split TINYINT(1) NOT NULL DEFAULT 0,
  post_type VARCHAR(20) NOT NULL DEFAULT 'rideShare',
  tags VARCHAR(500) NOT NULL DEFAULT '',
  distance_km DECIMAL(6,2) NULL,
  vehicle_type ENUM('car','bike','van') NULL,
  estimated_fare DECIMAL(10,2) NULL,
  asked_fare DECIMAL(10,2) NULL,
  surge_multiplier DECIMAL(4,2) NULL,
  status ENUM('active','matched','full','expired','cancelled','completed') NOT NULL DEFAULT 'active',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(id),
  INDEX idx_status_dep (status, departure_time),
  INDEX idx_status_user (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS ride_requests (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  ride_status_id INT UNSIGNED NOT NULL,
  requester_id INT UNSIGNED NOT NULL,
  request_type ENUM('companion','package') NOT NULL DEFAULT 'companion',
  message VARCHAR(500) NULL,
  package_description VARCHAR(255) NULL,
  package_size ENUM('s','m','l') NULL,
  package_weight DECIMAL(5,2) NULL,
  dropoff_contact VARCHAR(60) NULL,
  offer_fare DECIMAL(10,2) NULL,
  seats TINYINT UNSIGNED NOT NULL DEFAULT 1,
  status ENUM('pending','accepted','declined','cancelled','expired') NOT NULL DEFAULT 'pending',
  cancel_reason VARCHAR(255) NULL,
  expires_at DATETIME NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (ride_status_id) REFERENCES ride_statuses(id),
  FOREIGN KEY (requester_id) REFERENCES users(id),
  pending_key VARCHAR(30) GENERATED ALWAYS AS
    (IF(status = 'pending', CONCAT(ride_status_id, '-', requester_id), NULL)) STORED,
  INDEX idx_req_status (ride_status_id),
  INDEX idx_req_requester (requester_id),
  INDEX idx_req_requester_status (requester_id, status),
  INDEX idx_req_ride_status (ride_status_id, status),
  UNIQUE KEY uq_req_pending_pair (pending_key)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS chats (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  ride_request_id INT UNSIGNED NOT NULL UNIQUE,
  user_a_id INT UNSIGNED NOT NULL,
  user_b_id INT UNSIGNED NOT NULL,
  read_a_msg INT UNSIGNED NULL,
  read_b_msg INT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (ride_request_id) REFERENCES ride_requests(id),
  INDEX idx_chat_a (user_a_id),
  INDEX idx_chat_b (user_b_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS chat_messages (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  chat_id INT UNSIGNED NOT NULL,
  sender_id INT UNSIGNED NOT NULL,
  body VARCHAR(2000) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (chat_id) REFERENCES chats(id),
  FOREIGN KEY (sender_id) REFERENCES users(id),
  INDEX idx_chat_created (chat_id, created_at),
  INDEX idx_chat_msg_id (chat_id, id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS reviews (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  ride_status_id INT UNSIGNED NOT NULL,
  from_user_id INT UNSIGNED NOT NULL,
  to_user_id INT UNSIGNED NOT NULL,
  rating TINYINT UNSIGNED NOT NULL,
  comment VARCHAR(500) NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (ride_status_id) REFERENCES ride_statuses(id),
  FOREIGN KEY (from_user_id) REFERENCES users(id),
  FOREIGN KEY (to_user_id) REFERENCES users(id),
  UNIQUE KEY uq_review (ride_status_id, from_user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS reports (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  reporter_id INT UNSIGNED NOT NULL,
  reported_user_id INT UNSIGNED NOT NULL,
  ride_status_id INT UNSIGNED NULL,
  reason VARCHAR(500) NOT NULL,
  details VARCHAR(500) NOT NULL DEFAULT '',
  status ENUM('open','resolved','dismissed') NOT NULL DEFAULT 'open',
  admin_note VARCHAR(500) NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (reporter_id) REFERENCES users(id),
  FOREIGN KEY (reported_user_id) REFERENCES users(id),
  INDEX idx_report_status (status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS blocks (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  blocker_id INT UNSIGNED NOT NULL,
  blocked_id INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (blocker_id) REFERENCES users(id),
  FOREIGN KEY (blocked_id) REFERENCES users(id),
  UNIQUE KEY uq_block (blocker_id, blocked_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS refresh_tokens (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  token_hash CHAR(64) NOT NULL,
  family_id VARCHAR(36) NULL,
  rotated_at DATETIME NULL,
  replaced_by_id INT UNSIGNED NULL,
  expires_at DATETIME NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(id),
  INDEX idx_token_hash (token_hash),
  INDEX idx_refresh_family (family_id),
  INDEX idx_refresh_expires (expires_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS device_tokens (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  token VARCHAR(255) NOT NULL,
  platform ENUM('android','ios','web') NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(id),
  INDEX idx_device_token (token),
  INDEX idx_device_user (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS fare_rules (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  base_fare DECIMAL(8,2) NOT NULL,
  per_km DECIMAL(8,2) NOT NULL,
  per_minute DECIMAL(8,2) NOT NULL,
  minimum_fare DECIMAL(8,2) NOT NULL,
  commission_percent DECIMAL(5,2) NOT NULL,
  car_multiplier DECIMAL(4,2) NOT NULL DEFAULT 1.0,
  bike_multiplier DECIMAL(4,2) NOT NULL DEFAULT 0.6,
  van_multiplier DECIMAL(4,2) NOT NULL DEFAULT 1.4,
  peak_multiplier DECIMAL(4,2) NOT NULL DEFAULT 1.0,
  night_multiplier DECIMAL(4,2) NOT NULL DEFAULT 1.0,
  night_start_hour TINYINT UNSIGNED NOT NULL DEFAULT 22,
  night_end_hour TINYINT UNSIGNED NOT NULL DEFAULT 6,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS payments (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  ride_status_id INT UNSIGNED NULL,
  payer_id INT UNSIGNED NOT NULL,
  payee_id INT UNSIGNED NULL,
  amount DECIMAL(10,2) NOT NULL,
  commission DECIMAL(10,2) NOT NULL DEFAULT 0,
  method ENUM('cash','wallet','card') NOT NULL,
  status ENUM('paid','pending','refunded') NOT NULL,
  reference VARCHAR(100) NULL,
  idempotency_key VARCHAR(128) NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (ride_status_id) REFERENCES ride_statuses(id),
  FOREIGN KEY (payer_id) REFERENCES users(id),
  FOREIGN KEY (payee_id) REFERENCES users(id),
  INDEX idx_pay_payer (payer_id),
  INDEX idx_pay_payee (payee_id),
  INDEX idx_pay_created (created_at),
  INDEX idx_pay_ride_payer_status (ride_status_id, payer_id, status),
  INDEX idx_pay_payee_status_created (payee_id, status, created_at),
  INDEX idx_pay_payer_status_created (payer_id, status, created_at),
  UNIQUE KEY uq_payments_payer_idempotency (payer_id, idempotency_key)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS sos_events (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  ride_status_id INT UNSIGNED NULL,
  share_token VARCHAR(64) NOT NULL UNIQUE,
  message VARCHAR(300) NOT NULL DEFAULT '',
  last_lat DECIMAL(10,7) NULL,
  last_lng DECIMAL(10,7) NULL,
  status ENUM('active','acknowledged','resolved') NOT NULL DEFAULT 'active',
  share_expires_at DATETIME NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(id),
  FOREIGN KEY (ride_status_id) REFERENCES ride_statuses(id),
  INDEX idx_sos_status (status),
  INDEX idx_sos_ride_status (ride_status_id, status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE IF NOT EXISTS rate_limits (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  limit_key VARCHAR(120) NOT NULL,
  counter INT UNSIGNED NOT NULL DEFAULT 0,
  window_start DATETIME NOT NULL,
  UNIQUE KEY uq_rate (limit_key)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Uploaded images (avatars, driver documents) live in MySQL, served by
-- api/photos/get.php; nothing user-uploaded is ever a directly web-served file.
CREATE TABLE IF NOT EXISTS files (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  owner_id INT UNSIGNED NOT NULL,
  kind ENUM('avatar','driver_id','driver_licence') NOT NULL,
  mime VARCHAR(100) NOT NULL,
  bytes MEDIUMBLOB NOT NULL,
  size_bytes INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (owner_id) REFERENCES users(id),
  INDEX idx_files_owner (owner_id, kind),
  INDEX idx_files_owner_created (owner_id, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Last known position per participant of a ride, for the in-app OSM map.
CREATE TABLE IF NOT EXISTS ride_locations (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  ride_status_id INT UNSIGNED NOT NULL,
  user_id INT UNSIGNED NOT NULL,
  lat DECIMAL(10,7) NOT NULL,
  lng DECIMAL(10,7) NOT NULL,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uq_ride_user (ride_status_id, user_id),
  FOREIGN KEY (ride_status_id) REFERENCES ride_statuses(id),
  FOREIGN KEY (user_id) REFERENCES users(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Breadcrumb trail per participant, so the live map can draw the path
-- travelled (like inDrive/Uber). Pruned after a few hours and cleared when
-- a ride ends.
CREATE TABLE IF NOT EXISTS ride_location_points (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  ride_status_id INT UNSIGNED NOT NULL,
  user_id INT UNSIGNED NOT NULL,
  lat DECIMAL(10,7) NOT NULL,
  lng DECIMAL(10,7) NOT NULL,
  recorded_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_points_ride_user_time (ride_status_id, user_id, recorded_at),
  INDEX idx_points_ride_id (ride_status_id, id),
  FOREIGN KEY (ride_status_id) REFERENCES ride_statuses(id) ON DELETE CASCADE,
  FOREIGN KEY (user_id) REFERENCES users(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Money never leaves a wallet on the user's word alone: a withdrawal is a
-- request an admin approves or rejects. The balance is only debited on
-- approval (and the ledger row is written then).
CREATE TABLE IF NOT EXISTS withdrawal_requests (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  amount DECIMAL(10,2) NOT NULL,
  status ENUM('pending','approved','rejected') NOT NULL DEFAULT 'pending',
  hold_applied TINYINT(1) NOT NULL DEFAULT 0,
  note VARCHAR(300) NULL,
  admin_id INT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  decided_at DATETIME NULL,
  FOREIGN KEY (user_id) REFERENCES users(id),
  INDEX idx_withdraw_status (status, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Realtime fan-out queue for the standalone WebSocket server
-- (php/ws/server.php). Mutating endpoints insert one row per event inside
-- their own transaction; the socket process polls this table and pushes
-- rows to subscribed clients. No Redis or second HTTP listener needed.
-- Rows are pruned by the socket server, so this table stays small.
CREATE TABLE IF NOT EXISTS ws_events (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  topic VARCHAR(80) NOT NULL,
  payload MEDIUMTEXT NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_ws_events_topic (topic, id),
  INDEX idx_ws_events_created (created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- People a rider or driver wants to travel with again (both directions
-- use the same table). Cascades so deleting a test account stays easy.
CREATE TABLE IF NOT EXISTS favorites (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  favorite_user_id INT UNSIGNED NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uq_favorite (user_id, favorite_user_id),
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  FOREIGN KEY (favorite_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Driver mode: a verified driver goes online with a live position and the
-- seats they can take. Presence is only trusted for a few minutes (the app
-- refreshes it while online), so a crashed app never looks available.
CREATE TABLE IF NOT EXISTS driver_presence (
  user_id INT UNSIGNED PRIMARY KEY,
  lat DECIMAL(10,7) NOT NULL,
  lng DECIMAL(10,7) NOT NULL,
  vehicle_type ENUM('car','bike','van') NOT NULL DEFAULT 'car',
  seats_available TINYINT UNSIGNED NOT NULL DEFAULT 1,
  is_online TINYINT(1) NOT NULL DEFAULT 1,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  INDEX idx_presence_online_geo (is_online, lat, lng)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- A rider asking for a ride now (the inDrive-style demand side). Drivers
-- nearby bid; the rider accepts one and the pair continues as a normal
-- ride (ride_statuses + ride_requests + chat), so tracking, SOS, payment
-- and completion all keep working.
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
  INDEX idx_hail_status (status, expires_at),
  INDEX idx_hail_geo (status, origin_lat, origin_lng),
  INDEX idx_hail_rider_status (rider_id, status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- One live bid per driver per request: a driver can improve their fare.
CREATE TABLE IF NOT EXISTS hail_bids (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  hail_id INT UNSIGNED NOT NULL,
  driver_id INT UNSIGNED NOT NULL,
  fare DECIMAL(10,2) NULL,
  message VARCHAR(200) NULL,
  status ENUM('offered','accepted','declined','withdrawn') NOT NULL DEFAULT 'offered',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uq_hail_bid (hail_id, driver_id),
  INDEX idx_hail_bids_driver (driver_id, status),
  FOREIGN KEY (hail_id) REFERENCES hail_requests(id) ON DELETE CASCADE,
  FOREIGN KEY (driver_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Trusted people to alert in an emergency (max 5 per account, enforced by
-- the API). Kept separate from server-side SOS handling: the app shows them
-- and shares the live link with them.
CREATE TABLE IF NOT EXISTS emergency_contacts (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  name VARCHAR(100) NOT NULL,
  phone VARCHAR(30) NOT NULL,
  email VARCHAR(190) NULL,
  relation VARCHAR(50) NOT NULL DEFAULT '',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  INDEX idx_ec_user (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Append-only wallet ledger: every balance movement with balance-after,
-- so any balance can be explained. Amounts are integer paisa.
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

-- Single-use hashed tokens: password reset + email verification.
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

-- Per-channel SOS alert log (sent / skipped / failed).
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

-- Admin audit trail (web console + admin API + login events).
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
