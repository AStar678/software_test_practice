-- The fixed store source is the only active CRM source. Historical rows remain for audit and
-- foreign-key integrity, but no catalogue, grant or live projection may expose them.
INSERT IGNORE INTO organization_customer_sources(organization_id,source_key,display_name)
SELECT o.id,'store','商城' FROM organizations o;

UPDATE customer_sources SET active=(source_key='store');
UPDATE organization_customer_sources SET display_name='商城'
WHERE source_key='store';

UPDATE customer_source_fields
SET active=CASE WHEN source_key='store' AND field_key IN (
 'serial_no','user_name','member_expiry','member_note','member_saved','activity_count','no_win_count',
 'order_no','receiver_name','phone','address','transaction_no','express_company','express_no',
 'goods_info','order_amount','paid_amount','order_status','ordered_at','pay_status') THEN 1 ELSE 0 END;

UPDATE customer_source_fields SET import_column=0
WHERE source_key='store' AND field_key IN ('last_activity_date','record_title','record_date','record_status');

-- Source grants can only name the fixed store fields that are actually displayed, or fields needed
-- for their authorised calculations. Collection-wide store reads remain valid and project through
-- the same fixed allow-list in CrmPermissions/CrmStoreSummary.
DELETE FROM crm_field_grants
WHERE category='report'
   OR (category='source' AND (source_key<>'store' OR (field_key<>'' AND field_key NOT IN (
        'member_expiry','member_note','member_saved','activity_count','no_win_count',
        'order_no','goods_info','paid_amount','order_status','ordered_at','pay_status'))))
   OR (category='profile' AND (source_key<>'' OR (field_key<>'' AND field_key NOT IN (
        'kind','name','phone','email','profileSource','remarks','createdAt'))))
   OR (category='contact' AND (source_key<>'' OR (field_key<>'' AND field_key NOT IN (
        'name','title','phone','email'))))
   OR (category IN ('customer_task','follow_up','task_link') AND (source_key<>'' OR field_key<>''))
   OR (category='customer_task' AND action<>'read')
   OR (category='task_link' AND action<>'read')
   OR (category='follow_up' AND action NOT IN ('read','create'))
   OR (action<>'read' AND NOT (category='follow_up' AND action='create'));

DELETE FROM crm_source_customer_aliases WHERE source_key<>'store';

ALTER TABLE crm_field_grants DROP CHECK ck_crm_field_grant_category;
ALTER TABLE crm_field_grants DROP CHECK ck_crm_field_grant_shape;
ALTER TABLE crm_field_grants DROP CHECK ck_crm_field_grant_action;
ALTER TABLE crm_field_grants
 ADD CONSTRAINT ck_crm_field_grant_category CHECK(category IN (
   'profile','contact','source','task_link','customer_task','follow_up')),
 ADD CONSTRAINT ck_crm_field_grant_shape CHECK(
   (category='source' AND source_key='store')
   OR (category IN ('profile','contact') AND source_key='')
   OR (category IN ('task_link','customer_task','follow_up') AND source_key='' AND field_key='')
 ),
 ADD CONSTRAINT ck_crm_field_grant_action CHECK(
   action='read' OR (category='follow_up' AND action='create'));
