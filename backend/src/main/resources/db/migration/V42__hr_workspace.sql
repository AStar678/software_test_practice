-- PC HR workspace: explicit employee access, supplementary duties, contracts and private PDFs.
-- Existing employees receive no access, profile, contract or attachment during upgrade.
ALTER TABLE auth_sessions
 ADD COLUMN purpose VARCHAR(12) NOT NULL DEFAULT 'app',
 ADD CONSTRAINT ck_auth_session_purpose CHECK(purpose IN ('app','hr'));

ALTER TABLE organizations
 ADD COLUMN hr_access_version BIGINT NOT NULL DEFAULT 1,
 ADD CONSTRAINT ck_organization_hr_access_version CHECK(hr_access_version>0);

CREATE TABLE hr_access_grants (
 organization_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 active BOOLEAN NOT NULL DEFAULT TRUE,
 granted_by VARCHAR(36) NOT NULL,
 granted_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 revoked_by VARCHAR(36) NULL,
 revoked_at DATETIME(6) NULL,
 row_version BIGINT NOT NULL DEFAULT 1,
 PRIMARY KEY(organization_id,employee_id),
 CONSTRAINT fk_hr_access_employee FOREIGN KEY(organization_id,employee_id) REFERENCES users(organization_id,id),
 CONSTRAINT fk_hr_access_granted_by FOREIGN KEY(organization_id,granted_by) REFERENCES principals(organization_id,id),
 CONSTRAINT fk_hr_access_revoked_by FOREIGN KEY(organization_id,revoked_by) REFERENCES principals(organization_id,id),
 CONSTRAINT ck_hr_access_version CHECK(row_version>0),
 CONSTRAINT ck_hr_access_revocation CHECK((active=1 AND revoked_at IS NULL) OR (active=0 AND revoked_at IS NOT NULL))
) ENGINE=InnoDB;

CREATE TABLE hr_access_audit (
 id VARCHAR(36) NOT NULL,
 organization_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 action VARCHAR(12) NOT NULL,
 actor_id VARCHAR(36) NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(id),
 CONSTRAINT fk_hr_access_audit_employee FOREIGN KEY(organization_id,employee_id) REFERENCES users(organization_id,id),
 CONSTRAINT fk_hr_access_audit_actor FOREIGN KEY(organization_id,actor_id) REFERENCES principals(organization_id,id),
 CONSTRAINT ck_hr_access_audit_action CHECK(action IN ('grant','revoke')),
 KEY idx_hr_access_audit_employee(organization_id,employee_id,created_at)
) ENGINE=InnoDB;

CREATE TABLE hr_employee_profiles (
 organization_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 duties TEXT NULL,
 row_version BIGINT NOT NULL DEFAULT 1,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,employee_id),
 CONSTRAINT fk_hr_profile_employee FOREIGN KEY(organization_id,employee_id) REFERENCES users(organization_id,id),
 CONSTRAINT ck_hr_profile_version CHECK(row_version>0)
) ENGINE=InnoDB;

CREATE TABLE hr_contracts (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 contract_code VARCHAR(100) NOT NULL,
 start_date DATE NOT NULL,
 end_date DATE NULL,
 renewal_of_contract_id VARCHAR(36) NULL,
 created_by VARCHAR(36) NOT NULL,
 row_version BIGINT NOT NULL DEFAULT 1,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,id),
 UNIQUE KEY uq_hr_contract_org_employee(organization_id,id,employee_id),
 CONSTRAINT fk_hr_contract_employee FOREIGN KEY(organization_id,employee_id) REFERENCES users(organization_id,id),
 CONSTRAINT fk_hr_contract_renewal FOREIGN KEY(organization_id,renewal_of_contract_id,employee_id)
   REFERENCES hr_contracts(organization_id,id,employee_id),
 CONSTRAINT fk_hr_contract_creator FOREIGN KEY(organization_id,created_by) REFERENCES users(organization_id,id),
 CONSTRAINT ck_hr_contract_dates CHECK(end_date IS NULL OR end_date>=start_date),
 CONSTRAINT ck_hr_contract_code CHECK(CHAR_LENGTH(TRIM(contract_code)) BETWEEN 1 AND 100),
 CONSTRAINT ck_hr_contract_version CHECK(row_version>0),
 KEY idx_hr_contract_employee(organization_id,employee_id,start_date,end_date),
 KEY idx_hr_contract_expiry(organization_id,end_date)
) ENGINE=InnoDB;

CREATE TABLE hr_contract_attachments (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 contract_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 file_name VARCHAR(255) NOT NULL,
 content_type VARCHAR(100) NOT NULL,
 byte_size INT NOT NULL,
 sha256 CHAR(64) NOT NULL,
 content LONGBLOB NOT NULL,
 created_by VARCHAR(36) NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,id),
 CONSTRAINT fk_hr_attachment_contract FOREIGN KEY(organization_id,contract_id,employee_id)
   REFERENCES hr_contracts(organization_id,id,employee_id),
 CONSTRAINT fk_hr_attachment_creator FOREIGN KEY(organization_id,created_by) REFERENCES users(organization_id,id),
 CONSTRAINT ck_hr_attachment_type CHECK(content_type='application/pdf'),
 CONSTRAINT ck_hr_attachment_size CHECK(byte_size BETWEEN 1 AND 10485760 AND LENGTH(content)=byte_size),
 CONSTRAINT ck_hr_attachment_name CHECK(CHAR_LENGTH(TRIM(file_name)) BETWEEN 1 AND 255),
 KEY idx_hr_attachment_contract(organization_id,contract_id,created_at)
) ENGINE=InnoDB;

CREATE TABLE hr_audit (
 id VARCHAR(36) NOT NULL,
 organization_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 contract_id VARCHAR(36) NULL,
 action VARCHAR(60) NOT NULL,
 actor_id VARCHAR(36) NOT NULL,
 details_json JSON NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(id),
 CONSTRAINT fk_hr_audit_employee FOREIGN KEY(organization_id,employee_id) REFERENCES users(organization_id,id),
 CONSTRAINT fk_hr_audit_actor FOREIGN KEY(organization_id,actor_id) REFERENCES principals(organization_id,id),
 KEY idx_hr_audit_employee(organization_id,employee_id,created_at)
) ENGINE=InnoDB;
