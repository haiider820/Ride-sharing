-- Realtime event queue for the WebSocket server (idempotent migration).
-- Apply with: mysql co_ride < php/migrate_ws_events.sql

CREATE TABLE IF NOT EXISTS ws_events (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  topic VARCHAR(80) NOT NULL,
  payload MEDIUMTEXT NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_ws_events_topic (topic, id),
  INDEX idx_ws_events_created (created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
