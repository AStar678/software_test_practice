-- CRM information sources, source cards/details, import identity and time-limited field grants.
--
-- Existing customer/contact rows keep their IDs. Memberships gain a source identity so they are
-- presented under the matching information card, and the existing business-record history is
-- converted into source-card details under the customer it already belonged to. The legacy coarse
-- grants remain recorded but are deliberately not translated: the new field-level permissions are
-- configured explicitly by the founder and never widen an old grant.

-- Source and field definitions are product-level templates shared by every company. Only the
-- company-scoped cards, details, membership identities and grants hold company data.
CREATE TABLE customer_sources (
 source_key VARCHAR(48) NOT NULL,
 name VARCHAR(80) NOT NULL,
 default_customer_kind VARCHAR(12) NULL,
 display_order INT NOT NULL DEFAULT 0,
 active TINYINT(1) NOT NULL DEFAULT 1,
 row_version BIGINT NOT NULL DEFAULT 1,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(source_key),
 CONSTRAINT ck_customer_source_key CHECK(CHAR_LENGTH(TRIM(source_key)) BETWEEN 1 AND 48),
 CONSTRAINT ck_customer_source_name CHECK(CHAR_LENGTH(TRIM(name)) BETWEEN 1 AND 80),
 CONSTRAINT ck_customer_source_kind CHECK(default_customer_kind IS NULL OR default_customer_kind IN ('personal','company')),
 CONSTRAINT ck_customer_source_version CHECK(row_version>0)
) ENGINE=InnoDB;

CREATE TABLE customer_source_fields (
 source_key VARCHAR(48) NOT NULL,
 field_key VARCHAR(64) NOT NULL,
 header_name VARCHAR(120) NOT NULL,
 value_type VARCHAR(12) NOT NULL,
 section VARCHAR(12) NOT NULL,
 display_order INT NOT NULL DEFAULT 0,
 read_only TINYINT(1) NOT NULL DEFAULT 0,
 matching_key TINYINT(1) NOT NULL DEFAULT 0,
 detail_key TINYINT(1) NOT NULL DEFAULT 0,
 row_version BIGINT NOT NULL DEFAULT 1,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(source_key,field_key),
 CONSTRAINT fk_customer_source_field_source FOREIGN KEY(source_key)
   REFERENCES customer_sources(source_key) ON DELETE CASCADE,
 CONSTRAINT ck_customer_source_field_key CHECK(CHAR_LENGTH(TRIM(field_key)) BETWEEN 1 AND 64),
 CONSTRAINT ck_customer_source_field_header CHECK(CHAR_LENGTH(TRIM(header_name)) BETWEEN 1 AND 120),
 CONSTRAINT ck_customer_source_field_type CHECK(value_type IN ('text','integer','decimal','date','datetime','identifier')),
 CONSTRAINT ck_customer_source_field_section CHECK(section IN ('summary','detail')),
 CONSTRAINT ck_customer_source_field_version CHECK(row_version>0)
) ENGINE=InnoDB;

CREATE TABLE customer_source_cards (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 customer_id VARCHAR(36) NOT NULL,
 source_key VARCHAR(48) NOT NULL,
 summary_json JSON NOT NULL,
 row_version BIGINT NOT NULL DEFAULT 1,
 created_by VARCHAR(36) NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(organization_id,id),
 UNIQUE KEY uq_customer_source_card(organization_id,customer_id,source_key),
 CONSTRAINT fk_customer_source_card_customer FOREIGN KEY(organization_id,customer_id) REFERENCES customers(organization_id,id),
 CONSTRAINT fk_customer_source_card_source FOREIGN KEY(source_key) REFERENCES customer_sources(source_key),
 CONSTRAINT fk_customer_source_card_creator FOREIGN KEY(organization_id,created_by) REFERENCES users(organization_id,id),
 CONSTRAINT ck_customer_source_card_version CHECK(row_version>0)
) ENGINE=InnoDB;

CREATE TABLE customer_source_details (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 card_id VARCHAR(36) NOT NULL,
 detail_key VARCHAR(120) NOT NULL,
 data_json JSON NOT NULL,
 row_version BIGINT NOT NULL DEFAULT 1,
 created_by VARCHAR(36) NOT NULL,
 updated_by VARCHAR(36) NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 deleted_at DATETIME(6) NULL,
 deleted_by VARCHAR(36) NULL,
 PRIMARY KEY(organization_id,id),
 UNIQUE KEY uq_customer_source_detail(organization_id,card_id,detail_key),
 CONSTRAINT fk_customer_source_detail_card FOREIGN KEY(organization_id,card_id) REFERENCES customer_source_cards(organization_id,id),
 CONSTRAINT fk_customer_source_detail_creator FOREIGN KEY(organization_id,created_by) REFERENCES users(organization_id,id),
 CONSTRAINT fk_customer_source_detail_updater FOREIGN KEY(organization_id,updated_by) REFERENCES users(organization_id,id),
 CONSTRAINT fk_customer_source_detail_deleter FOREIGN KEY(organization_id,deleted_by) REFERENCES users(organization_id,id),
 CONSTRAINT ck_customer_source_detail_key CHECK(CHAR_LENGTH(TRIM(detail_key)) BETWEEN 1 AND 120),
 CONSTRAINT ck_customer_source_detail_version CHECK(row_version>0)
) ENGINE=InnoDB;

CREATE TABLE crm_field_grants (
 id VARCHAR(36) NOT NULL,
 organization_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 customer_id VARCHAR(36) NULL,
 category VARCHAR(16) NOT NULL,
 source_key VARCHAR(48) NOT NULL DEFAULT '',
 field_key VARCHAR(64) NOT NULL DEFAULT '',
 action VARCHAR(12) NOT NULL,
 effective_from DATETIME(6) NOT NULL,
 expires_at DATETIME(6) NULL,
 granted_by VARCHAR(36) NOT NULL,
 granted_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 row_version BIGINT NOT NULL DEFAULT 1,
 scope_slot VARCHAR(36) GENERATED ALWAYS AS (COALESCE(customer_id,'*')) STORED,
 PRIMARY KEY(id),
 UNIQUE KEY uq_crm_field_grant(organization_id,employee_id,scope_slot,category,source_key,field_key,action),
 KEY idx_crm_field_grant_lookup(organization_id,employee_id,category,source_key,field_key,action),
 KEY idx_crm_field_grant_customer(organization_id,customer_id),
 CONSTRAINT fk_crm_field_grant_organization FOREIGN KEY(organization_id) REFERENCES organizations(id),
 CONSTRAINT fk_crm_field_grant_employee FOREIGN KEY(organization_id,employee_id) REFERENCES users(organization_id,id),
 CONSTRAINT fk_crm_field_grant_customer FOREIGN KEY(organization_id,customer_id) REFERENCES customers(organization_id,id),
 CONSTRAINT fk_crm_field_grant_actor FOREIGN KEY(organization_id,granted_by) REFERENCES principals(organization_id,id),
 CONSTRAINT ck_crm_field_grant_category CHECK(category IN ('profile','contact','source','report')),
 CONSTRAINT ck_crm_field_grant_action CHECK(action IN ('read','create','update','delete')),
 CONSTRAINT ck_crm_field_grant_shape CHECK(
   (category='source' AND source_key<>'')
   OR (category IN ('profile','contact') AND source_key='')
   OR (category='report' AND source_key='' AND field_key='' AND action='read' AND customer_id IS NULL)),
 CONSTRAINT ck_crm_field_grant_field_shape CHECK(field_key='' OR action IN ('read','create','update')),
 CONSTRAINT ck_crm_field_grant_validity CHECK(expires_at IS NULL OR expires_at>effective_from),
 CONSTRAINT ck_crm_field_grant_version CHECK(row_version>0)
) ENGINE=InnoDB;

CREATE TABLE crm_grant_audit (
 id VARCHAR(36) NOT NULL,
 organization_id VARCHAR(36) NOT NULL,
 employee_id VARCHAR(36) NOT NULL,
 customer_id VARCHAR(36) NULL,
 category VARCHAR(16) NOT NULL,
 source_key VARCHAR(48) NOT NULL DEFAULT '',
 field_key VARCHAR(64) NOT NULL DEFAULT '',
 action VARCHAR(12) NOT NULL,
 effective_from DATETIME(6) NOT NULL,
 expires_at DATETIME(6) NULL,
 change_action VARCHAR(12) NOT NULL,
 actor_id VARCHAR(36) NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(id),
 CONSTRAINT fk_crm_grant_audit_organization FOREIGN KEY(organization_id) REFERENCES organizations(id),
 CONSTRAINT fk_crm_grant_audit_employee FOREIGN KEY(organization_id,employee_id) REFERENCES users(organization_id,id),
 CONSTRAINT fk_crm_grant_audit_actor FOREIGN KEY(organization_id,actor_id) REFERENCES principals(organization_id,id),
 CONSTRAINT ck_crm_grant_audit_change CHECK(change_action IN ('grant','revoke')),
 KEY idx_crm_grant_audit_target(organization_id,employee_id,created_at)
) ENGINE=InnoDB;

CREATE TABLE crm_record_audit (
 id VARCHAR(36) NOT NULL,
 organization_id VARCHAR(36) NOT NULL,
 object_type VARCHAR(24) NOT NULL,
 object_id VARCHAR(36) NOT NULL,
 customer_id VARCHAR(36) NOT NULL,
 action VARCHAR(12) NOT NULL,
 snapshot_json JSON NOT NULL,
 actor_id VARCHAR(36) NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 PRIMARY KEY(id),
 CONSTRAINT fk_crm_record_audit_customer FOREIGN KEY(organization_id,customer_id) REFERENCES customers(organization_id,id),
 CONSTRAINT fk_crm_record_audit_actor FOREIGN KEY(organization_id,actor_id) REFERENCES principals(organization_id,id),
 CONSTRAINT ck_crm_record_audit_type CHECK(object_type IN ('contact','source_card','source_detail','membership','membership_benefit')),
 CONSTRAINT ck_crm_record_audit_action CHECK(action IN ('delete')),
 KEY idx_crm_record_audit_customer(organization_id,customer_id,created_at)
) ENGINE=InnoDB;

-- Default sources for every company that exists at upgrade time. New companies keep an empty
-- catalogue until the founder registers their sources; no cross-company rows are ever copied.
INSERT INTO customer_sources(source_key,name,default_customer_kind,display_order)
SELECT s.source_key,s.name,s.default_customer_kind,s.display_order
FROM (
 SELECT 'store' AS source_key,'商城' AS name,NULL AS default_customer_kind,10 AS display_order
 UNION ALL SELECT 'annual_pass','演出年卡',NULL,20
 UNION ALL SELECT 'membership_service','会员服务',NULL,30
 UNION ALL SELECT 'visit','企业参访',NULL,40
 UNION ALL SELECT 'salon','沙龙',NULL,50
 UNION ALL SELECT 'other','其他业务',NULL,90
) s;

-- Import identity and per-row status are stored before any customer data is written. Chapter 3
-- confirms a prepared batch inside one transaction; the migration only establishes the durable
-- identity, template version, preview/result and row references.
CREATE TABLE crm_import_batches (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 source_key VARCHAR(48) NOT NULL,
 template_version BIGINT NOT NULL,
 status VARCHAR(12) NOT NULL,
 preview_json JSON NULL,
 result_json JSON NULL,
 created_by VARCHAR(36) NOT NULL,
 created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 updated_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
 confirmed_at DATETIME(6) NULL,
 row_version BIGINT NOT NULL DEFAULT 1,
 PRIMARY KEY(organization_id,id),
 UNIQUE KEY uq_crm_import_batch(organization_id,id),
 CONSTRAINT fk_crm_import_batch_source FOREIGN KEY(source_key) REFERENCES customer_sources(source_key),
 CONSTRAINT fk_crm_import_batch_creator FOREIGN KEY(organization_id,created_by) REFERENCES users(organization_id,id),
 CONSTRAINT ck_crm_import_batch_status CHECK(status IN ('preview','confirmed','discarded','failed')),
 CONSTRAINT ck_crm_import_batch_version CHECK(template_version>0 AND row_version>0)
) ENGINE=InnoDB;

CREATE TABLE crm_import_rows (
 organization_id VARCHAR(36) NOT NULL,
 id VARCHAR(36) NOT NULL,
 batch_id VARCHAR(36) NOT NULL,
 row_no INT NOT NULL,
 customer_id VARCHAR(36) NULL,
 detail_key VARCHAR(120) NULL,
 status VARCHAR(12) NOT NULL,
 message VARCHAR(400) NULL,
 original_json JSON NULL,
 resolved_json JSON NULL,
 PRIMARY KEY(organization_id,id),
 UNIQUE KEY uq_crm_import_row(organization_id,batch_id,row_no),
 CONSTRAINT fk_crm_import_row_batch FOREIGN KEY(organization_id,batch_id)
   REFERENCES crm_import_batches(organization_id,id) ON DELETE CASCADE,
 CONSTRAINT fk_crm_import_row_customer FOREIGN KEY(organization_id,customer_id) REFERENCES customers(organization_id,id),
 CONSTRAINT ck_crm_import_row_status CHECK(status IN ('new','updated','unchanged','conflict','error')),
 CONSTRAINT ck_crm_import_row_number CHECK(row_no>0)
) ENGINE=InnoDB;

ALTER TABLE customer_contacts
 ADD COLUMN deleted_at DATETIME(6) NULL,
 ADD COLUMN deleted_by VARCHAR(36) NULL,
 ADD CONSTRAINT fk_customer_contact_deleter FOREIGN KEY(organization_id,deleted_by) REFERENCES users(organization_id,id),
 ADD KEY idx_customer_contact_active(organization_id,customer_id,deleted_at);

ALTER TABLE customer_memberships
 ADD COLUMN source_key VARCHAR(48) NOT NULL DEFAULT 'membership_service' AFTER customer_id,
 ADD COLUMN deleted_at DATETIME(6) NULL,
 ADD COLUMN deleted_by VARCHAR(36) NULL,
 ADD CONSTRAINT fk_customer_membership_source FOREIGN KEY(source_key) REFERENCES customer_sources(source_key),
 ADD CONSTRAINT fk_customer_membership_deleter FOREIGN KEY(organization_id,deleted_by) REFERENCES users(organization_id,id),
 ADD KEY idx_customer_membership_source(organization_id,customer_id,source_key);

ALTER TABLE membership_benefits
 ADD COLUMN deleted_at DATETIME(6) NULL,
 ADD COLUMN deleted_by VARCHAR(36) NULL,
 ADD CONSTRAINT fk_membership_benefit_deleter FOREIGN KEY(organization_id,deleted_by) REFERENCES users(organization_id,id),
 ADD KEY idx_membership_benefit_active(organization_id,membership_id,deleted_at);

-- Field definitions are stable keys: the header/display name can change without moving grants.
INSERT INTO customer_source_fields(source_key,field_key,header_name,value_type,section,display_order,read_only,matching_key,detail_key)
SELECT f.source_key,f.field_key,f.header_name,f.value_type,f.section,f.display_order,f.read_only,f.matching_key,f.detail_key
FROM (
 SELECT 'store' source_key,'serial_no' field_key,'序号' header_name,'text' value_type,'summary' section,10 display_order,1 read_only,0 matching_key,0 detail_key
 UNION ALL SELECT 'store','user_name','用户名称','text','summary',20,1,1,0
 UNION ALL SELECT 'store','member_expiry','会员到期日','date','summary',30,0,0,0
 UNION ALL SELECT 'store','member_note','会员备注','text','summary',40,0,0,0
 UNION ALL SELECT 'store','member_saved','会员权益已省金额','decimal','summary',50,0,0,0
 UNION ALL SELECT 'store','activity_count','活动参与次数','integer','summary',60,0,0,0
 UNION ALL SELECT 'store','no_win_count','未中奖次数','integer','summary',70,0,0,0
 UNION ALL SELECT 'store','last_activity_date','最近活动日期','date','summary',900,1,0,0
 UNION ALL SELECT 'store','order_no','订单编号','identifier','detail',10,0,0,1
 UNION ALL SELECT 'store','receiver_name','收货人','text','detail',20,0,0,0
 UNION ALL SELECT 'store','phone','手机号','identifier','detail',30,0,0,0
 UNION ALL SELECT 'store','address','收货地址','text','detail',40,0,0,0
 UNION ALL SELECT 'store','transaction_no','交易单号','identifier','detail',50,0,0,0
 UNION ALL SELECT 'store','express_company','快递公司','text','detail',60,0,0,0
 UNION ALL SELECT 'store','express_no','快递单号','identifier','detail',70,0,0,0
 UNION ALL SELECT 'store','goods_info','商品信息','text','detail',80,0,0,0
 UNION ALL SELECT 'store','order_amount','订单金额','decimal','detail',90,0,0,0
 UNION ALL SELECT 'store','paid_amount','实付金额','decimal','detail',100,0,0,0
 UNION ALL SELECT 'store','order_status','订单状态','text','detail',110,0,0,0
 UNION ALL SELECT 'store','ordered_at','下单时间','datetime','detail',120,0,0,0
 UNION ALL SELECT 'store','pay_status','支付状态','text','detail',130,0,0,0
 UNION ALL SELECT 'store','record_title','历史业务标题','text','detail',900,1,0,0
 UNION ALL SELECT 'store','record_date','历史业务日期','date','detail',910,1,0,0
 UNION ALL SELECT 'store','record_status','历史业务状态','text','detail',920,1,0,0
 UNION ALL SELECT 'annual_pass','membership_type','会员类型','text','summary',10,0,0,0
 UNION ALL SELECT 'annual_pass','start_date','开始日期','date','summary',20,0,0,0
 UNION ALL SELECT 'annual_pass','end_date','到期日期','date','summary',30,0,0,0
 UNION ALL SELECT 'annual_pass','membership_status','生效状态','text','summary',40,1,0,0
 UNION ALL SELECT 'annual_pass','last_activity_date','最近活动日期','date','summary',900,1,0,0
 UNION ALL SELECT 'annual_pass','benefit_name','权益名称','text','detail',10,0,0,0
 UNION ALL SELECT 'annual_pass','fulfillment_mode','履约方式','text','detail',20,1,0,0
 UNION ALL SELECT 'annual_pass','quota_total','额度','integer','detail',30,0,0,0
 UNION ALL SELECT 'annual_pass','used_count','已使用次数','integer','detail',40,1,0,0
 UNION ALL SELECT 'annual_pass','remaining','剩余额度','integer','detail',50,1,0,0
 UNION ALL SELECT 'annual_pass','completed_on','完成日期','date','detail',60,1,0,0
 UNION ALL SELECT 'annual_pass','fulfillment_occurred_on','履约日期','date','detail',70,1,0,0
 UNION ALL SELECT 'annual_pass','fulfillment_amount','使用次数','integer','detail',80,1,0,0
 UNION ALL SELECT 'annual_pass','fulfillment_action','履约动作','text','detail',90,1,0,0
 UNION ALL SELECT 'annual_pass','record_title','历史业务标题','text','detail',900,1,0,0
 UNION ALL SELECT 'annual_pass','record_date','历史业务日期','date','detail',910,1,0,0
 UNION ALL SELECT 'annual_pass','record_status','历史业务状态','text','detail',920,1,0,0
 UNION ALL SELECT 'membership_service','membership_type','会员类型','text','summary',10,0,0,0
 UNION ALL SELECT 'membership_service','start_date','开始日期','date','summary',20,0,0,0
 UNION ALL SELECT 'membership_service','end_date','到期日期','date','summary',30,0,0,0
 UNION ALL SELECT 'membership_service','membership_status','生效状态','text','summary',40,1,0,0
 UNION ALL SELECT 'membership_service','last_activity_date','最近活动日期','date','summary',900,1,0,0
 UNION ALL SELECT 'membership_service','benefit_name','权益名称','text','detail',10,0,0,0
 UNION ALL SELECT 'membership_service','fulfillment_mode','履约方式','text','detail',20,1,0,0
 UNION ALL SELECT 'membership_service','quota_total','额度','integer','detail',30,0,0,0
 UNION ALL SELECT 'membership_service','used_count','已使用次数','integer','detail',40,1,0,0
 UNION ALL SELECT 'membership_service','remaining','剩余额度','integer','detail',50,1,0,0
 UNION ALL SELECT 'membership_service','completed_on','完成日期','date','detail',60,1,0,0
 UNION ALL SELECT 'membership_service','fulfillment_occurred_on','履约日期','date','detail',70,1,0,0
 UNION ALL SELECT 'membership_service','fulfillment_amount','使用次数','integer','detail',80,1,0,0
 UNION ALL SELECT 'membership_service','fulfillment_action','履约动作','text','detail',90,1,0,0
 UNION ALL SELECT 'membership_service','record_title','历史业务标题','text','detail',900,1,0,0
 UNION ALL SELECT 'membership_service','record_date','历史业务日期','date','detail',910,1,0,0
 UNION ALL SELECT 'membership_service','record_status','历史业务状态','text','detail',920,1,0,0
 UNION ALL SELECT 'visit','last_activity_date','最近活动日期','date','summary',900,1,0,0
 UNION ALL SELECT 'visit','activity_no','活动编号','identifier','detail',10,0,0,1
 UNION ALL SELECT 'visit','activity_title','活动主题','text','detail',20,0,0,0
 UNION ALL SELECT 'visit','activity_date','活动日期','date','detail',30,0,0,0
 UNION ALL SELECT 'visit','activity_site','活动地点','text','detail',40,0,0,0
 UNION ALL SELECT 'visit','note','活动备注','text','detail',50,0,0,0
 UNION ALL SELECT 'visit','record_title','历史业务标题','text','detail',900,1,0,0
 UNION ALL SELECT 'visit','record_date','历史业务日期','date','detail',910,1,0,0
 UNION ALL SELECT 'visit','record_status','历史业务状态','text','detail',920,1,0,0
 UNION ALL SELECT 'salon','last_activity_date','最近活动日期','date','summary',900,1,0,0
 UNION ALL SELECT 'salon','activity_no','活动编号','identifier','detail',10,0,0,1
 UNION ALL SELECT 'salon','activity_title','活动主题','text','detail',20,0,0,0
 UNION ALL SELECT 'salon','activity_date','活动日期','date','detail',30,0,0,0
 UNION ALL SELECT 'salon','activity_site','活动地点','text','detail',40,0,0,0
 UNION ALL SELECT 'salon','note','活动备注','text','detail',50,0,0,0
 UNION ALL SELECT 'salon','record_title','历史业务标题','text','detail',900,1,0,0
 UNION ALL SELECT 'salon','record_date','历史业务日期','date','detail',910,1,0,0
 UNION ALL SELECT 'salon','record_status','历史业务状态','text','detail',920,1,0,0
 UNION ALL SELECT 'other','last_activity_date','最近活动日期','date','summary',900,1,0,0
 UNION ALL SELECT 'other','note','业务备注','text','detail',10,0,0,0
 UNION ALL SELECT 'other','record_title','业务标题','text','detail',900,1,0,1
 UNION ALL SELECT 'other','record_date','业务日期','date','detail',910,1,0,0
 UNION ALL SELECT 'other','record_status','业务状态','text','detail',920,1,0,0
) f;

-- Existing memberships keep their identity, dates, benefits and fulfillment history. The source
-- identity is derived once (an annual-pass membership belongs to the annual-pass card, everything
-- else starts under the generic membership-service card) and can be corrected through the API.
UPDATE customer_memberships
SET source_key = CASE WHEN membership_type LIKE '%年卡%' THEN 'annual_pass' ELSE 'membership_service' END;

-- Convert existing business-record history into source cards and details. The business record ID is
-- the stable detail key, so re-running the same migration on an upgraded database stays idempotent.
INSERT INTO customer_source_cards(organization_id,id,customer_id,source_key,summary_json,created_by)
SELECT grouped.organization_id,UUID(),grouped.customer_id,grouped.source_key,
 JSON_OBJECT('last_activity_date',DATE_FORMAT(grouped.last_date,'%Y-%m-%d')),grouped.creator
FROM (
 SELECT brc.organization_id,brc.customer_id,
   CASE br.business_type
     WHEN 'order' THEN 'store'
     WHEN 'annual_pass' THEN 'annual_pass'
     WHEN 'service' THEN 'membership_service'
     WHEN 'visit' THEN 'visit'
     WHEN 'salon' THEN 'salon'
     ELSE 'other' END AS source_key,
   MAX(br.business_date) AS last_date,MIN(br.created_by) AS creator
 FROM business_records br
 JOIN business_record_customers brc ON brc.organization_id=br.organization_id AND brc.business_id=br.id
 GROUP BY brc.organization_id,brc.customer_id,CASE br.business_type
     WHEN 'order' THEN 'store'
     WHEN 'annual_pass' THEN 'annual_pass'
     WHEN 'service' THEN 'membership_service'
     WHEN 'visit' THEN 'visit'
     WHEN 'salon' THEN 'salon'
     ELSE 'other' END
) grouped
WHERE NOT EXISTS (
 SELECT 1 FROM customer_source_cards c WHERE c.organization_id=grouped.organization_id
   AND c.customer_id=grouped.customer_id AND c.source_key=grouped.source_key);

INSERT INTO customer_source_details(organization_id,id,card_id,detail_key,data_json,created_by)
SELECT brc.organization_id,UUID(),c.id,br.id,
 JSON_OBJECT('record_title',br.title,'record_date',DATE_FORMAT(br.business_date,'%Y-%m-%d'),'record_status',br.status),
 br.created_by
FROM business_records br
JOIN business_record_customers brc ON brc.organization_id=br.organization_id AND brc.business_id=br.id
JOIN customer_source_cards c ON c.organization_id=brc.organization_id AND c.customer_id=brc.customer_id
 AND c.source_key=CASE br.business_type
     WHEN 'order' THEN 'store'
     WHEN 'annual_pass' THEN 'annual_pass'
     WHEN 'service' THEN 'membership_service'
     WHEN 'visit' THEN 'visit'
     WHEN 'salon' THEN 'salon'
     ELSE 'other' END
WHERE NOT EXISTS (
 SELECT 1 FROM customer_source_details d WHERE d.organization_id=brc.organization_id
   AND d.card_id=c.id AND d.detail_key=br.id);
