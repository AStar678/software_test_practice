-- SMS outbox: the contract between the console/HR scan and the phone gateway (cn.pandora.smsgateway).
-- A message is written once with a stable idempotency key, claimed at most once at a time
-- (PENDING -> SENDING), and acknowledged with a real outcome (SENT/FAILED, back to PENDING while
-- attempts remain). Rows are per organization so the audit trail stays scoped.
CREATE TABLE sms_outbox (
 id VARCHAR(36) NOT NULL,
 organization_id VARCHAR(36) NOT NULL,
 recipient VARCHAR(32) NOT NULL,
 content VARCHAR(400) NOT NULL,
 status VARCHAR(12) NOT NULL DEFAULT 'PENDING',
 idempotency_key VARCHAR(120) NOT NULL,
 created_by VARCHAR(36) NULL,
 attempts INT NOT NULL DEFAULT 0,
 claimed_at DATETIME(6) NULL,
 result_code INT NULL,
 result_detail VARCHAR(255) NULL,
 sent_at DATETIME(6) NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY (id, organization_id),
 UNIQUE KEY uq_sms_outbox_idem (organization_id, idempotency_key),
 KEY idx_sms_outbox_status (status, created_at),
 CONSTRAINT fk_sms_outbox_org FOREIGN KEY (organization_id) REFERENCES organizations(id),
 CONSTRAINT ck_sms_outbox_status CHECK (status IN ('PENDING','SENDING','SENT','FAILED')),
 CONSTRAINT ck_sms_outbox_content CHECK (CHAR_LENGTH(TRIM(content)) BETWEEN 1 AND 400)
) ENGINE=InnoDB;

-- Labor-contract expiry alerts: one alert per contract, per recipient, per urgency band
-- (30/7/1 days remaining). The primary key is the dedup ledger: restarting the worker or a late
-- scan can never send the same band twice, while a renewal (a new contract row) starts fresh.
CREATE TABLE hr_contract_alerts (
 organization_id VARCHAR(36) NOT NULL,
 contract_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 band INT NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY (organization_id, contract_id, employee_id, band),
 CONSTRAINT fk_hr_alert_org FOREIGN KEY (organization_id) REFERENCES organizations(id)
) ENGINE=InnoDB;
