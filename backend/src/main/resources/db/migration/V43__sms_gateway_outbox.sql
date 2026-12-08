-- Outbox between the administrator console and the dedicated phone gateway.
-- One row = one message to the single configured administrator phone. The gateway claims a row
-- with a compare-and-set update, then acknowledges it with the real send outcome; rows stuck in
-- SENDING are reclaimed after two minutes so a dead phone cannot stall the queue.
CREATE TABLE sms_outbox (
  id VARCHAR(36) NOT NULL,
  organization_id VARCHAR(36) NOT NULL,
  recipient VARCHAR(32) NOT NULL,
  content VARCHAR(500) NOT NULL,
  status VARCHAR(16) NOT NULL DEFAULT 'PENDING',
  attempts INT NOT NULL DEFAULT 0,
  result_code INT NULL,
  result_detail VARCHAR(255) NULL,
  idempotency_key VARCHAR(80) NULL,
  created_by VARCHAR(36) NULL,
  created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  claimed_at DATETIME(6) NULL,
  sent_at DATETIME(6) NULL,
  PRIMARY KEY(id),
  UNIQUE KEY uq_sms_outbox_idempotency(organization_id, idempotency_key),
  KEY idx_sms_outbox_pending(status, created_at),
  CONSTRAINT ck_sms_outbox_status CHECK(status IN ('PENDING','SENDING','SENT','FAILED'))
) ENGINE=InnoDB;
