-- Excel import: template flags, durable batch provenance, source-name aliases for re-import and a
-- plan snapshot that confirmation re-validates before writing.
--
-- customer_source_fields gains three presentation/import flags:
--  * required     - the workbook must contain this column;
--  * import_column- the field is read from the workbook (historical display fields are not);
--  * active       - a template update can retire a field without deleting grant/audit history.
-- Every source needs the matching "用户名称" column because the workbook's second column is fixed.

ALTER TABLE customer_source_fields
 ADD COLUMN required TINYINT(1) NOT NULL DEFAULT 0 AFTER detail_key,
 ADD COLUMN import_column TINYINT(1) NOT NULL DEFAULT 1 AFTER required,
 ADD COLUMN active TINYINT(1) NOT NULL DEFAULT 1 AFTER import_column;

-- The five sources that predate the import feature did not have a matching field. Add it as the
-- read-only display/matching value; it is never written into the source summary.
INSERT INTO customer_source_fields(source_key,field_key,header_name,value_type,section,display_order,
  read_only,matching_key,detail_key,required,import_column,active)
SELECT s.source_key,'user_name','用户名称','text','summary',5,1,1,0,1,1,1
FROM customer_sources s
WHERE s.source_key<>'store'
  AND NOT EXISTS (SELECT 1 FROM customer_source_fields f
                  WHERE f.source_key=s.source_key AND f.field_key='user_name');

-- Required import columns. A required column may still be blank in a row (blank means "keep the
-- existing value"); it only has to exist in the header.
UPDATE customer_source_fields SET required=1,import_column=1
WHERE (source_key='store' AND field_key IN ('user_name','order_no'))
   OR (source_key IN ('visit','salon') AND field_key IN ('user_name','activity_no'))
   OR (source_key='other' AND field_key IN ('user_name','record_title'));

-- Historical/derived fields are display-only. The store's 序号 stays importable but read-only.
UPDATE customer_source_fields SET import_column=0
WHERE field_key IN ('last_activity_date','record_date','record_status','membership_status',
                    'benefit_name','fulfillment_mode','quota_total','used_count','remaining',
                    'completed_on','fulfillment_occurred_on','fulfillment_amount','fulfillment_action')
   OR (source_key IN ('store','annual_pass','membership_service','visit','salon','other')
       AND field_key LIKE 'record\_%');

-- Confirmed source-name aliases. They let a renamed customer still be found by the name that was
-- already confirmed for this source. A current-name match that points at a different customer is
-- reported as a conflict instead of being silently preferred.
CREATE TABLE crm_source_customer_aliases (
 organization_id VARCHAR(36) NOT NULL,
 source_key VARCHAR(48) NOT NULL,
 source_name VARCHAR(200) NOT NULL,
 customer_id VARCHAR(36) NOT NULL,
 created_by VARCHAR(36) NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,source_key,source_name),
 KEY idx_crm_source_alias_customer(organization_id,customer_id),
 CONSTRAINT fk_crm_source_alias_source FOREIGN KEY(source_key) REFERENCES customer_sources(source_key),
 CONSTRAINT fk_crm_source_alias_customer FOREIGN KEY(organization_id,customer_id)
   REFERENCES customers(organization_id,id),
 CONSTRAINT fk_crm_source_alias_creator FOREIGN KEY(organization_id,created_by)
   REFERENCES users(organization_id,id),
 CONSTRAINT ck_crm_source_alias_name CHECK(CHAR_LENGTH(TRIM(source_name)) BETWEEN 1 AND 200)
) ENGINE=InnoDB;

-- Batch provenance and the validated plan used by confirmation. preview_json is the display view;
-- plan_json is the internal write plan with the record versions captured at preview time.
ALTER TABLE crm_import_batches
 ADD COLUMN file_name VARCHAR(255) NULL AFTER source_key,
 ADD COLUMN file_hash CHAR(64) NULL AFTER file_name,
 ADD COLUMN sheet_name VARCHAR(120) NULL AFTER file_hash,
 ADD COLUMN plan_json JSON NULL AFTER preview_json,
 ADD COLUMN error_json JSON NULL AFTER plan_json,
 ADD COLUMN confirmed_by VARCHAR(36) NULL AFTER confirmed_at,
 ADD COLUMN discarded_at DATETIME(6) NULL AFTER confirmed_by,
 ADD CONSTRAINT fk_crm_import_batch_confirmer FOREIGN KEY(organization_id,confirmed_by)
   REFERENCES users(organization_id,id),
 ADD KEY idx_crm_import_batch_file(organization_id,created_by,source_key,file_hash),
 ADD KEY idx_crm_import_batch_status(organization_id,status,created_at);

ALTER TABLE crm_import_rows
 ADD COLUMN card_id VARCHAR(36) NULL AFTER customer_id,
 ADD COLUMN customer_name VARCHAR(200) NULL AFTER card_id,
 ADD CONSTRAINT fk_crm_import_row_card FOREIGN KEY(organization_id,card_id)
   REFERENCES customer_source_cards(organization_id,id),
 ADD KEY idx_crm_import_row_customer(organization_id,batch_id,customer_id);
