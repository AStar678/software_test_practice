-- Optional customer link on task versions and the independent customer-link grant category.
--
-- The link lives on each version, so a pending proposal never changes the effective task, calendar,
-- customer page or report before approval. Existing versions remain unlinked (NULL).

ALTER TABLE task_versions
 ADD COLUMN customer_id VARCHAR(36) NULL AFTER parent_task_id,
 ADD CONSTRAINT fk_task_version_customer FOREIGN KEY(organization_id,customer_id)
   REFERENCES customers(organization_id,id),
 ADD KEY idx_task_version_customer(organization_id,customer_id);

-- A dedicated version fences cached task write replays after any customer grant/revocation changes.
ALTER TABLE organizations
 ADD COLUMN customer_link_version BIGINT NOT NULL DEFAULT 1,
 ADD CONSTRAINT ck_organization_customer_link_version CHECK(customer_link_version>0);

ALTER TABLE crm_field_grants DROP CHECK ck_crm_field_grant_category;
ALTER TABLE crm_field_grants DROP CHECK ck_crm_field_grant_shape;

ALTER TABLE crm_field_grants
 ADD CONSTRAINT ck_crm_field_grant_category CHECK(category IN ('profile','contact','source','report','task_link')),
 ADD CONSTRAINT ck_crm_field_grant_shape CHECK(
   (category='source' AND source_key<>'')
   OR (category IN ('profile','contact') AND source_key='')
   OR (category='task_link' AND source_key='' AND field_key='')
   OR (category='report' AND source_key='' AND field_key='' AND action='read' AND customer_id IS NULL));
