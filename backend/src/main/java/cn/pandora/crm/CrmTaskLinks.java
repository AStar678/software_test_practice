package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.Db;
import org.springframework.stereotype.Component;

import java.util.LinkedHashMap;
import java.util.Map;

import static cn.pandora.common.Db.s;

/**
 * Read/write projection for the optional task customer link. Every exposed customer value requires
 * the current customer name and the independent task-link read grant; the raw customer id is never
 * returned on its own.
 */
@Component
public class CrmTaskLinks {
    private final Db db;
    private final CrmPermissions permissions;

    public CrmTaskLinks(Db db, CrmPermissions permissions) {
        this.db = db;
        this.permissions = permissions;
    }

    public Map<String,Object> customerView(Actor actor, String customerId) {
        if (customerId == null || !permissions.canSeeTaskLink(actor, customerId)) return null;
        var row = db.find("SELECT id,name FROM customers WHERE organization_id=? AND id=?",
                actor.organizationId(), customerId);
        if (row == null) return null;
        Map<String,Object> view = new LinkedHashMap<>();
        view.put("id", s(row, "id"));
        view.put("name", s(row, "name"));
        return view;
    }

    public String customerName(Actor actor, String customerId) {
        Map<String,Object> view = customerView(actor, customerId);
        return view == null ? null : s(view, "name");
    }

    public Map<String,Object> customerForTask(Actor actor, String taskId) {
        if (taskId == null) return null;
        var row = db.find("SELECT v.customer_id FROM tasks t JOIN task_versions v "
                + "ON v.organization_id=t.organization_id AND v.id=t.current_version_id "
                + "WHERE t.organization_id=? AND t.id=? AND t.deleted_at IS NULL", actor.organizationId(), taskId);
        return row == null ? null : customerView(actor, s(row, "customerId"));
    }

    public void requireChange(Actor actor, String oldCustomerId, String newCustomerId) {
        permissions.requireTaskLinkChange(actor, oldCustomerId, newCustomerId);
    }

    public boolean canReplaceOrClear(Actor actor, String oldCustomerId) {
        return oldCustomerId == null || permissions.canRemoveTaskLink(actor, oldCustomerId);
    }

    public void requireApplicantChange(Actor applicant, String oldCustomerId, String newCustomerId) {
        permissions.requireApplicantTaskLinkChange(applicant, oldCustomerId, newCustomerId);
    }
}
