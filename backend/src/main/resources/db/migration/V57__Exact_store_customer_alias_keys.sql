-- Match the fixed-store alias key to exact customer-name matching, including databases
-- that already completed V55/V56 before the alias key was corrected.
ALTER TABLE crm_source_customer_aliases
 MODIFY source_name VARCHAR(200) CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_bin NOT NULL;
