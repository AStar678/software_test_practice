package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import org.springframework.stereotype.Service;

import java.util.LinkedHashMap;
import java.util.Map;

import static cn.pandora.common.Db.n;
import static cn.pandora.common.Db.s;

/** Customer follow-ups are separate from employee logs and task comments. */
@Service
public class CrmFollowUpService {
    private final Db db;
    private final CrmPermissions permissions;

    public CrmFollowUpService(Db db, CrmPermissions permissions) {
        this.db = db;
        this.permissions = permissions;
    }

    public void requireCreate(Actor actor, String customerId) {
        permissions.requireEmployee(actor);
        permissions.requireCustomerExists(actor, customerId);
        permissions.requireVisibleCustomer(actor, customerId);
        permissions.requireCollection(actor, customerId, CrmPermissions.FOLLOW_UP, "", CrmPermissions.CREATE);
    }

    public Map<String,Object> create(Actor actor, String customerId, Map<String,Object> input) {
        requireCreate(actor, customerId);
        if (input == null || input.size() != 1 || !(input.get("body") instanceof String body)
                || body.isBlank() || body.length() > 4000)
            throw new ApiException(400, "INVALID_INPUT", "请输入不超过 4000 字的跟进内容");
        db.update("INSERT INTO crm_follow_up_logs(organization_id,id,customer_id,body,author_id) VALUES(?,?,?,?,?)",
                actor.organizationId(), Db.id(), customerId, body.strip(), actor.id());
        return Map.of("created", true);
    }

    public Map<String,Object> preview(Actor actor, String customerId, int max) {
        boolean readable;
        try {
            permissions.requireEmployee(actor);
            permissions.requireCustomerExists(actor, customerId);
            permissions.requireVisibleCustomer(actor, customerId);
            permissions.requireCollection(actor, customerId, CrmPermissions.FOLLOW_UP, "", CrmPermissions.READ);
            readable = true;
        } catch (ApiException error) {
            if (error.status == 403 || error.status == 404) readable = false;
            else throw error;
        }
        if (!readable) return Map.of("readable", false, "items", java.util.List.of());
        var rows = db.list("SELECT l.id,l.body,l.created_at,u.display_name AS author_name "
                        + "FROM crm_follow_up_logs l JOIN users u ON u.organization_id=l.organization_id AND u.id=l.author_id "
                        + "WHERE l.organization_id=? AND l.customer_id=? ORDER BY l.created_at DESC,l.id DESC LIMIT ?",
                actor.organizationId(), customerId, Math.max(1, Math.min(20, max)));
        return Map.of("readable", true, "items", rows);
    }

    public Map<String,Object> list(Actor actor, String customerId, String rawLimit, String rawOffset) {
        permissions.requireEmployee(actor);
        permissions.requireCustomerExists(actor, customerId);
        permissions.requireVisibleCustomer(actor, customerId);
        permissions.requireCollection(actor, customerId, CrmPermissions.FOLLOW_UP, "", CrmPermissions.READ);
        int limit = pageNumber(rawLimit, 20, 1, 100);
        int offset = pageNumber(rawOffset, 0, 0, Integer.MAX_VALUE);
        var rows = db.list("SELECT l.id,l.body,l.created_at,u.display_name AS author_name "
                        + "FROM crm_follow_up_logs l JOIN users u ON u.organization_id=l.organization_id AND u.id=l.author_id "
                        + "WHERE l.organization_id=? AND l.customer_id=? ORDER BY l.created_at DESC,l.id DESC LIMIT ? OFFSET ?",
                actor.organizationId(), customerId, limit, offset);
        long total = n(db.one("SELECT COUNT(*) AS total FROM crm_follow_up_logs WHERE organization_id=? AND customer_id=?",
                actor.organizationId(), customerId), "total");
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("items", rows);
        result.put("total", total);
        result.put("limit", limit);
        result.put("offset", offset);
        return result;
    }

    private static int pageNumber(String raw, int fallback, int min, int max) {
        if (raw == null || raw.isBlank()) return fallback;
        try { return Math.max(min, Math.min(max, Integer.parseInt(raw))); }
        catch (NumberFormatException error) { throw new ApiException(400, "INVALID_INPUT", "分页参数无效"); }
    }
}
