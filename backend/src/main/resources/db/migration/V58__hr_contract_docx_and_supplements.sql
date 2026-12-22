-- DOCX labor contracts and per-contract supplementary terms.
-- Existing PDF attachments and contracts remain untouched; missing terms are explicitly unset.

ALTER TABLE hr_contract_attachments DROP CHECK ck_hr_attachment_type;
ALTER TABLE hr_contract_attachments
 ADD CONSTRAINT ck_hr_attachment_type CHECK(content_type IN (
   'application/pdf',
   'application/vnd.openxmlformats-officedocument.wordprocessingml.document'));

CREATE TABLE hr_contract_supplements (
 organization_id VARCHAR(36) NOT NULL,
 contract_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 work_content TEXT NULL,
 work_location TEXT NULL,
 probation_period TEXT NULL,
 probation_salary TEXT NULL,
 regular_salary TEXT NULL,
 salary_structure TEXT NULL,
 pay_day TEXT NULL,
 working_hours TEXT NULL,
 leave_arrangement TEXT NULL,
 social_insurance TEXT NULL,
 benefits TEXT NULL,
 labor_protection TEXT NULL,
 other_terms TEXT NULL,
 signing_date DATE NULL,
 row_version BIGINT NOT NULL DEFAULT 1,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,contract_id),
 CONSTRAINT fk_hr_supplement_contract FOREIGN KEY(organization_id,contract_id,employee_id)
   REFERENCES hr_contracts(organization_id,id,employee_id),
 CONSTRAINT ck_hr_supplement_version CHECK(row_version>0)
) ENGINE=InnoDB;
