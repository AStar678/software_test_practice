-- Administrators can initialize the first HR contract, so contract/attachment/event creators are
-- principals (employee or administrator), not users. Existing employee-owned rows remain valid.
ALTER TABLE hr_contracts DROP FOREIGN KEY fk_hr_contract_creator;
ALTER TABLE hr_contracts
 ADD CONSTRAINT fk_hr_contract_creator FOREIGN KEY(organization_id,created_by)
 REFERENCES principals(organization_id,id);

ALTER TABLE hr_contract_attachments DROP FOREIGN KEY fk_hr_attachment_creator;
ALTER TABLE hr_contract_attachments
 ADD CONSTRAINT fk_hr_attachment_creator FOREIGN KEY(organization_id,created_by)
 REFERENCES principals(organization_id,id);

ALTER TABLE hr_contract_events DROP FOREIGN KEY fk_hr_event_creator;
ALTER TABLE hr_contract_events
 ADD CONSTRAINT fk_hr_event_creator FOREIGN KEY(organization_id,created_by)
 REFERENCES principals(organization_id,id);
