-- Independent personal-item writes and new task creation serialize only by actor.
-- Keep this mutex separate from users/principals: locking a user row exclusively would
-- deadlock creators assigning tasks to each other through the assignee foreign keys.
CREATE TABLE actor_write_guards (
 organization_id VARCHAR(36) NOT NULL,
 actor_id VARCHAR(36) NOT NULL,
 PRIMARY KEY (organization_id,actor_id),
 CONSTRAINT fk_actor_write_guard_principal FOREIGN KEY (organization_id,actor_id)
  REFERENCES principals(organization_id,id) ON DELETE CASCADE
) ENGINE=InnoDB;
