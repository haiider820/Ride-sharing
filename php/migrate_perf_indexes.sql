-- Performance indexes (migration, idempotent).
-- Apply with: mysql co_ride < php/migrate_perf_indexes.sql
--
-- Every index is created only when missing (information_schema guard +
-- prepared statement), so the file is safe to re-run on MySQL 8 and
-- MariaDB. Existing indexes are left alone; note idx_req_status /
-- idx_req_requester become redundant once the composite request indexes
-- below exist, but dropping them is optional housekeeping, not required.
--
-- The duplicate-pending-request guard is LAST on purpose: if duplicate
-- pending rows already exist its UNIQUE index creation fails, after all
-- plain indexes above have been applied. Pre-check first:
--   SELECT ride_status_id, requester_id, COUNT(*) c FROM ride_requests
--    WHERE status = 'pending' GROUP BY 1, 2 HAVING c > 1;
-- Resolve any rows it returns (keep the newest pending per pair, expire
-- or cancel the rest) before re-running this file.
-- After this migration, requests/create.php should catch SQLSTATE 23000
-- on insert and answer the existing 'already requested' validation error
-- instead of a 500 (that endpoint is outside this change).


-- presence/nearby bounding-box + online filter
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'driver_presence' AND INDEX_NAME = 'idx_presence_online_geo');
SET @sql = IF(@exists = 0,
  'ALTER TABLE driver_presence ADD INDEX idx_presence_online_geo (is_online, lat, lng)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- hail/nearby bounding-box on pickup (status,expires_at already exists as idx_hail_status)
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'hail_requests' AND INDEX_NAME = 'idx_hail_geo');
SET @sql = IF(@exists = 0,
  'ALTER TABLE hail_requests ADD INDEX idx_hail_geo (status, origin_lat, origin_lng)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- hail/mine + create replace-own-search
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'hail_requests' AND INDEX_NAME = 'idx_hail_rider_status');
SET @sql = IF(@exists = 0,
  'ALTER TABLE hail_requests ADD INDEX idx_hail_rider_status (rider_id, status)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- driver's own bids batch load
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'hail_bids' AND INDEX_NAME = 'idx_hail_bids_driver');
SET @sql = IF(@exists = 0,
  'ALTER TABLE hail_bids ADD INDEX idx_hail_bids_driver (driver_id, status)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- requests/mine + active_participation
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'ride_requests' AND INDEX_NAME = 'idx_req_requester_status');
SET @sql = IF(@exists = 0,
  'ALTER TABLE ride_requests ADD INDEX idx_req_requester_status (requester_id, status)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- requests/incoming, accept, tracking involvement
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'ride_requests' AND INDEX_NAME = 'idx_req_ride_status');
SET @sql = IF(@exists = 0,
  'ALTER TABLE ride_requests ADD INDEX idx_req_ride_status (ride_status_id, status)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- active_participation + statuses/mine
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'ride_statuses' AND INDEX_NAME = 'idx_status_user_status_dep');
SET @sql = IF(@exists = 0,
  'ALTER TABLE ride_statuses ADD INDEX idx_status_user_status_dep (user_id, status, departure_time)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- driver earnings aggregates
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'payments' AND INDEX_NAME = 'idx_pay_payee_status_created');
SET @sql = IF(@exists = 0,
  'ALTER TABLE payments ADD INDEX idx_pay_payee_status_created (payee_id, status, created_at)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- payer history / completion checks
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'payments' AND INDEX_NAME = 'idx_pay_payer_status_created');
SET @sql = IF(@exists = 0,
  'ALTER TABLE payments ADD INDEX idx_pay_payer_status_created (payer_id, status, created_at)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- profile reviews
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reviews' AND INDEX_NAME = 'idx_reviews_to_created');
SET @sql = IF(@exists = 0,
  'ALTER TABLE reviews ADD INDEX idx_reviews_to_created (to_user_id, created_at)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- admin driver queue
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'users' AND INDEX_NAME = 'idx_users_driver_status');
SET @sql = IF(@exists = 0,
  'ALTER TABLE users ADD INDEX idx_users_driver_status (driver_status)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- SOS per ride
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sos_events' AND INDEX_NAME = 'idx_sos_ride_status');
SET @sql = IF(@exists = 0,
  'ALTER TABLE sos_events ADD INDEX idx_sos_ride_status (ride_status_id, status)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- jobs/expire prune
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'refresh_tokens' AND INDEX_NAME = 'idx_refresh_expires');
SET @sql = IF(@exists = 0,
  'ALTER TABLE refresh_tokens ADD INDEX idx_refresh_expires (expires_at)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- register-token lookup/dedupe
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'device_tokens' AND INDEX_NAME = 'idx_device_token');
SET @sql = IF(@exists = 0,
  'ALTER TABLE device_tokens ADD INDEX idx_device_token (token)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- push fan-out per user
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'device_tokens' AND INDEX_NAME = 'idx_device_user');
SET @sql = IF(@exists = 0,
  'ALTER TABLE device_tokens ADD INDEX idx_device_user (user_id)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- chat cursor pages + unread range counts
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'chat_messages' AND INDEX_NAME = 'idx_chat_msg_id');
SET @sql = IF(@exists = 0,
  'ALTER TABLE chat_messages ADD INDEX idx_chat_msg_id (chat_id, id)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- tracking delta (since_id) + latest-page cap
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'ride_location_points' AND INDEX_NAME = 'idx_points_ride_id');
SET @sql = IF(@exists = 0,
  'ALTER TABLE ride_location_points ADD INDEX idx_points_ride_id (ride_status_id, id)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- blocked-pair check, reverse direction
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'blocks' AND INDEX_NAME = 'idx_block_reverse');
SET @sql = IF(@exists = 0,
  'ALTER TABLE blocks ADD INDEX idx_block_reverse (blocked_id, blocker_id)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- jobs/expire prune
SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'rate_limits' AND INDEX_NAME = 'idx_rate_window');
SET @sql = IF(@exists = 0,
  'ALTER TABLE rate_limits ADD INDEX idx_rate_window (window_start)', 'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- Duplicate pending request protection: MySQL has no partial unique
-- index, so a generated column holds the pair key only while pending
-- (NULL otherwise, and NULLs never collide in a UNIQUE index).
SET @exists = (SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'ride_requests'
    AND COLUMN_NAME = 'pending_key');
SET @sql = IF(@exists = 0,
  'ALTER TABLE ride_requests ADD COLUMN pending_key VARCHAR(30)
     GENERATED ALWAYS AS (IF(status = ''pending'',
       CONCAT(ride_status_id, ''-'', requester_id), NULL)) STORED',
  'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @exists = (SELECT COUNT(*) FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'ride_requests'
    AND INDEX_NAME = 'uq_req_pending_pair');
SET @sql = IF(@exists = 0,
  'ALTER TABLE ride_requests ADD UNIQUE INDEX uq_req_pending_pair (pending_key)',
  'DO 0');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
