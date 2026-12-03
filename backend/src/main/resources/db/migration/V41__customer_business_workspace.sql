-- Customer, membership, business contribution and scoped functional permissions.
-- New domain data starts empty and never grants authority to existing employees during upgrade.
ALTER TABLE organizations
 ADD COLUMN customer_business_version BIGINT NOT NULL DEFAULT 1,
 ADD CONSTRAINT ck_organization_customer_business_version CHECK(customer_business_version>0);

CREATE TABLE customers (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 kind VARCHAR(12) NOT NULL,
 name VARCHAR(200) NOT NULL,
 phone VARCHAR(40) NULL,
 email VARCHAR(200) NULL,
 service_need TEXT NULL,
 row_version BIGINT NOT NULL DEFAULT 1,
 created_by VARCHAR(36) NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,id),
 UNIQUE KEY uq_customer_org_id(organization_id,id),
 CONSTRAINT fk_customer_organization FOREIGN KEY(organization_id) REFERENCES organizations(id),
 CONSTRAINT fk_customer_creator FOREIGN KEY(organization_id,created_by) REFERENCES users(organization_id,id),
 CONSTRAINT ck_customer_kind CHECK(kind IN ('personal','company')),
 CONSTRAINT ck_customer_name CHECK(CHAR_LENGTH(TRIM(name)) BETWEEN 1 AND 200),
 CONSTRAINT ck_customer_version CHECK(row_version>0),
 KEY idx_customer_name(organization_id,kind,name)
) ENGINE=InnoDB;

CREATE TABLE customer_contacts (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 customer_id VARCHAR(36) NOT NULL,
 name VARCHAR(100) NOT NULL,
 title VARCHAR(100) NULL,
 phone VARCHAR(40) NULL,
 email VARCHAR(200) NULL,
 row_version BIGINT NOT NULL DEFAULT 1,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,id),
 UNIQUE KEY uq_customer_contact_org_id(organization_id,id),
 CONSTRAINT fk_customer_contact_customer FOREIGN KEY(organization_id,customer_id) REFERENCES customers(organization_id,id),
 CONSTRAINT ck_customer_contact_name CHECK(CHAR_LENGTH(TRIM(name)) BETWEEN 1 AND 100),
 CONSTRAINT ck_customer_contact_version CHECK(row_version>0),
 KEY idx_customer_contact_customer(organization_id,customer_id,name)
) ENGINE=InnoDB;

CREATE TABLE customer_business_grants (
 organization_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 permission_code VARCHAR(32) NOT NULL,
 scope_type VARCHAR(12) NOT NULL,
 granted_by VARCHAR(36) NOT NULL,
 granted_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 row_version BIGINT NOT NULL DEFAULT 1,
 PRIMARY KEY(organization_id,employee_id,permission_code),
 CONSTRAINT fk_business_grant_employee FOREIGN KEY(organization_id,employee_id) REFERENCES users(organization_id,id),
 CONSTRAINT fk_business_grant_actor FOREIGN KEY(organization_id,granted_by) REFERENCES principals(organization_id,id),
 CONSTRAINT ck_business_grant_permission CHECK(permission_code IN ('customer_read','customer_write','business_write','employee_stats')),
 CONSTRAINT ck_business_grant_scope CHECK((permission_code='employee_stats' AND scope_type='all') OR (permission_code<>'employee_stats' AND scope_type IN ('all','selected'))),
 CONSTRAINT ck_business_grant_version CHECK(row_version>0)
) ENGINE=InnoDB;

CREATE TABLE customer_business_grant_customers (
 organization_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 permission_code VARCHAR(32) NOT NULL,
 customer_id VARCHAR(36) NOT NULL,
 PRIMARY KEY(organization_id,employee_id,permission_code,customer_id),
 CONSTRAINT fk_business_grant_scope_grant FOREIGN KEY(organization_id,employee_id,permission_code)
   REFERENCES customer_business_grants(organization_id,employee_id,permission_code) ON DELETE CASCADE,
 CONSTRAINT fk_business_grant_scope_customer FOREIGN KEY(organization_id,customer_id) REFERENCES customers(organization_id,id),
 KEY idx_business_grant_scope_customer(organization_id,customer_id)
) ENGINE=InnoDB;

CREATE TABLE customer_business_grant_audit (
 id VARCHAR(36) NOT NULL,
 organization_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 permission_code VARCHAR(32) NOT NULL,
 action VARCHAR(12) NOT NULL,
 scope_type VARCHAR(12) NOT NULL,
 customer_ids_json JSON NOT NULL,
 actor_id VARCHAR(36) NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(id),
 CONSTRAINT fk_business_grant_audit_employee FOREIGN KEY(organization_id,employee_id) REFERENCES users(organization_id,id),
 CONSTRAINT fk_business_grant_audit_actor FOREIGN KEY(organization_id,actor_id) REFERENCES principals(organization_id,id),
 CONSTRAINT ck_business_grant_audit_action CHECK(action IN ('grant','revoke')),
 KEY idx_business_grant_audit_target(organization_id,employee_id,created_at)
) ENGINE=InnoDB;

CREATE TABLE business_records (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 title VARCHAR(200) NOT NULL,
 business_type VARCHAR(32) NOT NULL,
 business_date DATE NOT NULL,
 status VARCHAR(12) NOT NULL DEFAULT 'pending',
 owner_employee_id VARCHAR(36) NOT NULL,
 created_by VARCHAR(36) NOT NULL,
 row_version BIGINT NOT NULL DEFAULT 1,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,id),
 UNIQUE KEY uq_business_record_org_id(organization_id,id),
 CONSTRAINT fk_business_record_owner FOREIGN KEY(organization_id,owner_employee_id) REFERENCES users(organization_id,id),
 CONSTRAINT fk_business_record_creator FOREIGN KEY(organization_id,created_by) REFERENCES users(organization_id,id),
 CONSTRAINT ck_business_record_type CHECK(business_type IN ('order','annual_pass','service','visit','salon','other')),
 CONSTRAINT ck_business_record_status CHECK(status IN ('pending','happened','cancelled')),
 CONSTRAINT ck_business_record_title CHECK(CHAR_LENGTH(TRIM(title)) BETWEEN 1 AND 200),
 CONSTRAINT ck_business_record_version CHECK(row_version>0),
 KEY idx_business_record_date(organization_id,business_date,status),
 KEY idx_business_record_owner(organization_id,owner_employee_id,business_date)
) ENGINE=InnoDB;

CREATE TABLE business_record_customers (
 organization_id VARCHAR(36) NOT NULL,
 business_id VARCHAR(36) NOT NULL,
 customer_id VARCHAR(36) NOT NULL,
 PRIMARY KEY(organization_id,business_id,customer_id),
 CONSTRAINT fk_business_record_customer_record FOREIGN KEY(organization_id,business_id) REFERENCES business_records(organization_id,id) ON DELETE CASCADE,
 CONSTRAINT fk_business_record_customer_customer FOREIGN KEY(organization_id,customer_id) REFERENCES customers(organization_id,id),
 KEY idx_business_record_customer_customer(organization_id,customer_id,business_id)
) ENGINE=InnoDB;

CREATE TABLE business_record_participants (
 organization_id VARCHAR(36) NOT NULL,
 business_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 PRIMARY KEY(organization_id,business_id,employee_id),
 CONSTRAINT fk_business_participant_record FOREIGN KEY(organization_id,business_id) REFERENCES business_records(organization_id,id) ON DELETE CASCADE,
 CONSTRAINT fk_business_participant_employee FOREIGN KEY(organization_id,employee_id) REFERENCES users(organization_id,id)
) ENGINE=InnoDB;

CREATE TABLE business_contributions (
 organization_id VARCHAR(36) NOT NULL,
 business_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 contribution_role VARCHAR(12) NOT NULL,
 business_date DATE NOT NULL,
 business_type VARCHAR(32) NOT NULL,
 owner_slot VARCHAR(36) GENERATED ALWAYS AS (CASE WHEN contribution_role='owner' THEN business_id ELSE NULL END) STORED,
 PRIMARY KEY(organization_id,business_id,employee_id),
 UNIQUE KEY uq_business_contribution_owner(organization_id,owner_slot),
 CONSTRAINT fk_business_contribution_record FOREIGN KEY(organization_id,business_id) REFERENCES business_records(organization_id,id),
 CONSTRAINT fk_business_contribution_employee FOREIGN KEY(organization_id,employee_id) REFERENCES users(organization_id,id),
 CONSTRAINT ck_business_contribution_role CHECK(contribution_role IN ('owner','participant')),
 KEY idx_business_contribution_employee(organization_id,employee_id,business_date)
) ENGINE=InnoDB;

CREATE TABLE customer_memberships (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 customer_id VARCHAR(36) NOT NULL,
 membership_type VARCHAR(100) NOT NULL,
 start_date DATE NOT NULL,
 end_date DATE NOT NULL,
 created_by VARCHAR(36) NOT NULL,
 row_version BIGINT NOT NULL DEFAULT 1,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,id),
 UNIQUE KEY uq_customer_membership_org_id(organization_id,id),
 CONSTRAINT fk_customer_membership_customer FOREIGN KEY(organization_id,customer_id) REFERENCES customers(organization_id,id),
 CONSTRAINT fk_customer_membership_creator FOREIGN KEY(organization_id,created_by) REFERENCES users(organization_id,id),
 CONSTRAINT ck_customer_membership_dates CHECK(start_date<=end_date),
 CONSTRAINT ck_customer_membership_type CHECK(CHAR_LENGTH(TRIM(membership_type)) BETWEEN 1 AND 100),
 CONSTRAINT ck_customer_membership_version CHECK(row_version>0),
 KEY idx_customer_membership_customer(organization_id,customer_id,start_date,end_date)
) ENGINE=InnoDB;

CREATE TABLE membership_benefits (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 membership_id VARCHAR(36) NOT NULL,
 name VARCHAR(120) NOT NULL,
 fulfillment_mode VARCHAR(12) NOT NULL,
 quota_total INT NULL,
 used_count INT NOT NULL DEFAULT 0,
 completed_on DATE NULL,
 row_version BIGINT NOT NULL DEFAULT 1,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,id),
 UNIQUE KEY uq_membership_benefit_org_id(organization_id,id),
 CONSTRAINT fk_membership_benefit_membership FOREIGN KEY(organization_id,membership_id) REFERENCES customer_memberships(organization_id,id),
 CONSTRAINT ck_membership_benefit_mode CHECK(fulfillment_mode IN ('quota','completion')),
 CONSTRAINT ck_membership_benefit_quota CHECK(
   (fulfillment_mode='quota' AND quota_total IS NOT NULL AND quota_total>0 AND used_count>=0 AND used_count<=quota_total AND completed_on IS NULL)
   OR (fulfillment_mode='completion' AND quota_total IS NULL AND used_count=0)),
 CONSTRAINT ck_membership_benefit_name CHECK(CHAR_LENGTH(TRIM(name)) BETWEEN 1 AND 120),
 CONSTRAINT ck_membership_benefit_version CHECK(row_version>0)
) ENGINE=InnoDB;

CREATE TABLE benefit_fulfillments (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 benefit_id VARCHAR(36) NOT NULL,
 occurred_on DATE NOT NULL,
 action VARCHAR(12) NOT NULL,
 amount INT NOT NULL DEFAULT 0,
 created_by VARCHAR(36) NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,id),
 CONSTRAINT fk_benefit_fulfillment_benefit FOREIGN KEY(organization_id,benefit_id) REFERENCES membership_benefits(organization_id,id),
 CONSTRAINT fk_benefit_fulfillment_creator FOREIGN KEY(organization_id,created_by) REFERENCES users(organization_id,id),
 CONSTRAINT ck_benefit_fulfillment_action CHECK(
   (action='use' AND amount>0) OR (action='complete' AND amount=0)),
 KEY idx_benefit_fulfillment_benefit(organization_id,benefit_id,occurred_on)
) ENGINE=InnoDB;
