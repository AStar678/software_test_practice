-- Per-batch workbook choices survive conflict resolution and confirmation.
ALTER TABLE crm_import_batches ADD COLUMN mapping_json JSON NULL AFTER sheet_name;
