CREATE TABLE hr_reminder_confirmations (
  id VARCHAR(36) NOT NULL PRIMARY KEY,
  organization_id VARCHAR(36) NOT NULL,
  actor_id VARCHAR(36) NOT NULL,
  channel VARCHAR(16) NOT NULL,
  candidate_hash VARCHAR(64) NOT NULL,
  expires_at BIGINT NOT NULL,
  queued INT NULL,
  created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  INDEX idx_hr_reminder_confirmations_expiry (expires_at)
);
