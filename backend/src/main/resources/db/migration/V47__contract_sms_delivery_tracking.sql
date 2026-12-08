ALTER TABLE hr_contract_alerts
 ADD COLUMN end_date DATE NOT NULL DEFAULT '1970-01-01',
 ADD COLUMN outbox_id VARCHAR(36) NULL,
 DROP PRIMARY KEY,
 ADD PRIMARY KEY (organization_id,contract_id,employee_id,band,end_date);
