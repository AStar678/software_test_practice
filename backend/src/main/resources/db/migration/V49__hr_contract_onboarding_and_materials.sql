-- HR onboarding contracts, signed原件, correction/amendment/termination history and effective-term projection.
-- Existing attachments are deliberately kept as unconfirmed legacy materials; migration never guesses
-- that an old upload was a signed contract.

ALTER TABLE hr_contract_attachments
 ADD COLUMN material_type VARCHAR(24) NOT NULL DEFAULT 'legacy_attachment' AFTER content_type,
 ADD COLUMN effective_date DATE NULL AFTER material_type,
 ADD COLUMN reason VARCHAR(500) NULL AFTER effective_date,
 ADD COLUMN replaces_attachment_id VARCHAR(36) NULL AFTER reason,
 ADD COLUMN superseded_by_attachment_id VARCHAR(36) NULL AFTER replaces_attachment_id,
 ADD CONSTRAINT ck_hr_attachment_material CHECK(material_type IN
   ('signed_contract','legacy_attachment','correction','amendment','termination')),
 ADD CONSTRAINT fk_hr_attachment_replaces FOREIGN KEY(organization_id,replaces_attachment_id)
   REFERENCES hr_contract_attachments(organization_id,id),
 ADD CONSTRAINT fk_hr_attachment_superseded FOREIGN KEY(organization_id,superseded_by_attachment_id)
   REFERENCES hr_contract_attachments(organization_id,id),
 ADD KEY idx_hr_attachment_material(organization_id,contract_id,material_type,created_at);

CREATE TABLE hr_contract_events (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 contract_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 event_type VARCHAR(32) NOT NULL,
 reason VARCHAR(500) NOT NULL,
 effective_date DATE NULL,
 before_json JSON NULL,
 after_json JSON NULL,
 attachment_id VARCHAR(36) NULL,
 created_by VARCHAR(36) NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,id),
 CONSTRAINT fk_hr_event_contract FOREIGN KEY(organization_id,contract_id,employee_id)
   REFERENCES hr_contracts(organization_id,id,employee_id),
 CONSTRAINT fk_hr_event_attachment FOREIGN KEY(organization_id,attachment_id)
   REFERENCES hr_contract_attachments(organization_id,id),
 CONSTRAINT fk_hr_event_creator FOREIGN KEY(organization_id,created_by) REFERENCES users(organization_id,id),
 CONSTRAINT ck_hr_event_type CHECK(event_type IN
   ('registration_correction','term_amendment','termination','attachment_correction')),
 CONSTRAINT ck_hr_event_reason CHECK(CHAR_LENGTH(TRIM(reason)) BETWEEN 1 AND 500),
 KEY idx_hr_event_contract(organization_id,contract_id,created_at,id)
) ENGINE=InnoDB;

-- One row per contract: the current effective term used by expiry/reminder queries. History remains in
-- hr_contracts and hr_contract_events; this projection is updated in the same transaction as each event.
CREATE TABLE hr_contract_terms (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 contract_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 effective_date DATE NOT NULL,
 end_date DATE NULL,
 open_ended BOOLEAN NOT NULL,
 termination_date DATE NULL,
 termination_reason VARCHAR(500) NULL,
 row_version BIGINT NOT NULL DEFAULT 1,
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,id),
 UNIQUE KEY uq_hr_terms_effective(organization_id,contract_id,effective_date),
 CONSTRAINT fk_hr_terms_contract FOREIGN KEY(organization_id,contract_id,employee_id)
   REFERENCES hr_contracts(organization_id,id,employee_id),
 CONSTRAINT ck_hr_terms_open_ended CHECK(open_ended IN (0,1)),
 CONSTRAINT ck_hr_terms_dates CHECK(end_date IS NULL OR end_date>=effective_date),
 CONSTRAINT ck_hr_terms_version CHECK(row_version>0),
 KEY idx_hr_terms_expiry(organization_id,termination_date,end_date),
 KEY idx_hr_terms_lookup(organization_id,contract_id,effective_date)
) ENGINE=InnoDB;

INSERT INTO hr_contract_terms(organization_id,id,contract_id,employee_id,effective_date,end_date,open_ended)
SELECT organization_id,UUID(),id,employee_id,start_date,end_date,CASE WHEN end_date IS NULL THEN 1 ELSE 0 END
FROM hr_contracts;
