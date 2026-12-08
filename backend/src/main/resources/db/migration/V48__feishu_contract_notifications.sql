CREATE TABLE employee_feishu_bindings (
 organization_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 open_id VARCHAR(128) NOT NULL,
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,employee_id),
 UNIQUE KEY uq_feishu_employee(organization_id,open_id),
 CONSTRAINT fk_feishu_binding_user FOREIGN KEY(organization_id,employee_id) REFERENCES users(organization_id,id)
) ENGINE=InnoDB;

CREATE TABLE feishu_contract_outbox (
 id VARCHAR(36) NOT NULL,
 organization_id VARCHAR(36) NOT NULL,
 contract_id VARCHAR(36) NOT NULL,
 subject_employee_id VARCHAR(36) NOT NULL,
 recipient_employee_id VARCHAR(36) NOT NULL,
 recipient_open_id VARCHAR(128) NOT NULL,
 end_date DATE NOT NULL,
 band INT NOT NULL,
 content VARCHAR(1000) NOT NULL,
 status VARCHAR(16) NOT NULL DEFAULT 'PENDING',
 attempts INT NOT NULL DEFAULT 0,
 claimed_at DATETIME(6) NULL,
 first_attempt_at DATETIME(6) NULL,
 next_attempt_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 message_id VARCHAR(128) NULL,
 result_detail VARCHAR(255) NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 sent_at DATETIME(6) NULL,
 PRIMARY KEY(id),
 UNIQUE KEY uq_feishu_contract_band(organization_id,contract_id,recipient_employee_id,end_date,band),
 KEY idx_feishu_outbox(status,next_attempt_at),
 CONSTRAINT fk_feishu_outbox_org FOREIGN KEY(organization_id) REFERENCES organizations(id),
 CONSTRAINT ck_feishu_outbox_status CHECK(status IN ('PENDING','SENDING','SENT','FAILED','CANCELLED'))
) ENGINE=InnoDB;
