-- Preserve existing profile/service_need and source history; introduce independent profile fields.
ALTER TABLE customers
 ADD COLUMN profile_source VARCHAR(200) NULL AFTER email,
 ADD COLUMN remarks TEXT NULL AFTER service_need;

-- Source identities are company scoped even though the historical field definitions are shared.
CREATE TABLE organization_customer_sources (
 organization_id VARCHAR(36) NOT NULL,
 source_key VARCHAR(48) NOT NULL,
 display_name VARCHAR(80) NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,source_key),
 CONSTRAINT fk_org_customer_source_org FOREIGN KEY(organization_id) REFERENCES organizations(id),
 CONSTRAINT fk_org_customer_source_definition FOREIGN KEY(source_key) REFERENCES customer_sources(source_key),
 CONSTRAINT ck_org_customer_source_name CHECK(CHAR_LENGTH(TRIM(display_name)) BETWEEN 1 AND 80)
) ENGINE=InnoDB;

INSERT INTO organization_customer_sources(organization_id,source_key,display_name)
SELECT o.id,s.source_key,s.name FROM organizations o CROSS JOIN customer_sources s;

ALTER TABLE customer_source_cards
 ADD CONSTRAINT fk_crm_card_company_source FOREIGN KEY(organization_id,source_key)
 REFERENCES organization_customer_sources(organization_id,source_key);
ALTER TABLE customer_memberships
 ADD CONSTRAINT fk_crm_membership_company_source FOREIGN KEY(organization_id,source_key)
 REFERENCES organization_customer_sources(organization_id,source_key);
ALTER TABLE crm_import_batches
 ADD CONSTRAINT fk_crm_batch_company_source FOREIGN KEY(organization_id,source_key)
 REFERENCES organization_customer_sources(organization_id,source_key);
ALTER TABLE crm_source_customer_aliases
 ADD CONSTRAINT fk_crm_alias_company_source FOREIGN KEY(organization_id,source_key)
 REFERENCES organization_customer_sources(organization_id,source_key);

ALTER TABLE customer_source_fields ADD COLUMN display_label VARCHAR(120) NULL AFTER header_name;
UPDATE customer_source_fields SET display_label=header_name;
ALTER TABLE customer_source_fields MODIFY COLUMN display_label VARCHAR(120) NOT NULL;

CREATE TABLE crm_follow_up_logs (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 customer_id VARCHAR(36) NOT NULL,
 body TEXT NOT NULL,
 author_id VARCHAR(36) NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,id),
 CONSTRAINT fk_crm_follow_up_customer FOREIGN KEY(organization_id,customer_id) REFERENCES customers(organization_id,id),
 CONSTRAINT fk_crm_follow_up_author FOREIGN KEY(organization_id,author_id) REFERENCES principals(organization_id,id),
 CONSTRAINT ck_crm_follow_up_body CHECK(CHAR_LENGTH(TRIM(body)) BETWEEN 1 AND 4000),
 KEY idx_crm_follow_up_customer(organization_id,customer_id,created_at,id)
) ENGINE=InnoDB;

-- Old grant/audit rows remain intact. New grants use separate read/create categories.
ALTER TABLE crm_field_grants DROP CHECK ck_crm_field_grant_category;
ALTER TABLE crm_field_grants DROP CHECK ck_crm_field_grant_shape;
ALTER TABLE crm_field_grants
 ADD CONSTRAINT ck_crm_field_grant_category CHECK(category IN ('profile','contact','source','report','task_link','customer_task','follow_up')),
 ADD CONSTRAINT ck_crm_field_grant_shape CHECK(
  (category='source' AND source_key<>'')
  OR (category IN ('profile','contact') AND source_key='')
  OR (category='report' AND source_key='' AND field_key='' AND action='read' AND customer_id IS NULL)
  OR (category IN ('task_link','customer_task','follow_up') AND source_key='' AND field_key='')
 );

-- The PC import writes these actor columns. The composite principal key retains company isolation.
ALTER TABLE customers DROP FOREIGN KEY fk_customer_creator;
ALTER TABLE customers ADD CONSTRAINT fk_customer_creator FOREIGN KEY(organization_id,created_by) REFERENCES principals(organization_id,id);
ALTER TABLE customer_source_cards DROP FOREIGN KEY fk_customer_source_card_creator;
ALTER TABLE customer_source_cards ADD CONSTRAINT fk_customer_source_card_creator FOREIGN KEY(organization_id,created_by) REFERENCES principals(organization_id,id);
ALTER TABLE customer_source_details DROP FOREIGN KEY fk_customer_source_detail_creator;
ALTER TABLE customer_source_details ADD CONSTRAINT fk_customer_source_detail_creator FOREIGN KEY(organization_id,created_by) REFERENCES principals(organization_id,id);
ALTER TABLE customer_source_details DROP FOREIGN KEY fk_customer_source_detail_updater;
ALTER TABLE customer_source_details ADD CONSTRAINT fk_customer_source_detail_updater FOREIGN KEY(organization_id,updated_by) REFERENCES principals(organization_id,id);
ALTER TABLE customer_source_details DROP FOREIGN KEY fk_customer_source_detail_deleter;
ALTER TABLE customer_source_details ADD CONSTRAINT fk_customer_source_detail_deleter FOREIGN KEY(organization_id,deleted_by) REFERENCES principals(organization_id,id);
ALTER TABLE crm_import_batches DROP FOREIGN KEY fk_crm_import_batch_creator;
ALTER TABLE crm_import_batches ADD CONSTRAINT fk_crm_import_batch_creator FOREIGN KEY(organization_id,created_by) REFERENCES principals(organization_id,id);
ALTER TABLE crm_import_batches DROP FOREIGN KEY fk_crm_import_batch_confirmer;
ALTER TABLE crm_import_batches ADD CONSTRAINT fk_crm_import_batch_confirmer FOREIGN KEY(organization_id,confirmed_by) REFERENCES principals(organization_id,id);
ALTER TABLE crm_source_customer_aliases DROP FOREIGN KEY fk_crm_source_alias_creator;
ALTER TABLE crm_source_customer_aliases ADD CONSTRAINT fk_crm_source_alias_creator FOREIGN KEY(organization_id,created_by) REFERENCES principals(organization_id,id);
