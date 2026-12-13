package cn.pandora.hr;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import org.springframework.stereotype.Service;

import java.util.*;

import static cn.pandora.common.Db.s;

@Service
public class HrAccessService {
    private final Db db;

    public HrAccessService(Db db) { this.db = db; }

    public boolean active(Actor actor) {
        if (actor == null || actor.administrator() || !actor.business() || !actor.hrSession()) return false;
        return db.find("SELECT 1 AS ok FROM hr_access_grants WHERE organization_id=? AND employee_id=? AND active=1",
                actor.organizationId(), actor.id()) != null;
    }

    public void require(Actor actor) {
        if (!active(actor)) throw new ApiException(403, "HR_ACCESS_REQUIRED", "当前账号没有人事工作区权限");
    }

    /** An effective HR grant requires an active account, a legal placement and an active grant. */
    public boolean hasEffectiveHr(String organizationId) {
        return db.find("SELECT 1 AS ok FROM hr_access_grants g "
                + "JOIN users u ON u.organization_id=g.organization_id AND u.id=g.employee_id "
                + "JOIN principals p ON p.organization_id=u.organization_id AND p.id=u.id AND p.account_type='employee' "
                + "JOIN employee_placements ep ON ep.organization_id=u.organization_id AND ep.employee_id=u.id "
                + "JOIN positions pos ON pos.organization_id=ep.organization_id AND pos.id=ep.position_id "
                + "WHERE g.organization_id=? AND g.active=1 AND u.active=1 AND p.active=1 "
                + "AND ep.position_id IS NOT NULL AND (ep.placement_type='founder' OR ep.department_id IS NOT NULL) "
                + "LIMIT 1", organizationId) != null;
    }

    public Map<String,Object> grants(Actor actor) {
        requireAdmin(actor);
        List<Map<String,Object>> grants = db.list("SELECT g.employee_id,g.active,g.granted_at,g.revoked_at,g.row_version,"
                + "u.display_name,d.name AS department_name,t.name AS team_name FROM hr_access_grants g "
                + "JOIN users u ON u.organization_id=g.organization_id AND u.id=g.employee_id "
                + "LEFT JOIN employee_placements ep ON ep.organization_id=u.organization_id AND ep.employee_id=u.id "
                + "LEFT JOIN departments d ON d.organization_id=ep.organization_id AND d.id=ep.department_id "
                + "LEFT JOIN teams t ON t.organization_id=ep.organization_id AND t.id=ep.team_id "
                + "WHERE g.organization_id=? ORDER BY u.display_name", actor.organizationId());
        List<Map<String,Object>> employees = db.list("SELECT u.id,u.display_name,u.active,d.name AS department_name,t.name AS team_name "
                + "FROM users u JOIN principals p ON p.organization_id=u.organization_id AND p.id=u.id AND p.account_type='employee' "
                + "LEFT JOIN employee_placements ep ON ep.organization_id=u.organization_id AND ep.employee_id=u.id "
                + "LEFT JOIN departments d ON d.organization_id=ep.organization_id AND d.id=ep.department_id "
                + "LEFT JOIN teams t ON t.organization_id=ep.organization_id AND t.id=ep.team_id "
                + "WHERE u.organization_id=? ORDER BY u.active DESC,u.display_name,u.id", actor.organizationId());
        return Map.of("items", grants, "employees", employees);
    }

    public Map<String,Object> grant(Actor actor, String employeeId) {
        requireAdmin(actor);
        var employee = db.find("SELECT u.id,u.display_name FROM users u JOIN principals p "
                + "ON p.organization_id=u.organization_id AND p.id=u.id AND p.account_type='employee' "
                + "WHERE u.organization_id=? AND u.id=? AND u.active=1 AND p.active=1", actor.organizationId(), employeeId);
        if (employee == null) throw new ApiException(404, "EMPLOYEE_NOT_FOUND", "员工不存在或已停用");
        var existing = db.find("SELECT * FROM hr_access_grants WHERE organization_id=? AND employee_id=?",
                actor.organizationId(), employeeId);
        if (existing == null) {
            db.update("INSERT INTO hr_access_grants(organization_id,employee_id,active,granted_by) VALUES(?,?,1,?)",
                    actor.organizationId(), employeeId, actor.id());
        } else {
            db.update("UPDATE hr_access_grants SET active=1,revoked_by=NULL,revoked_at=NULL,granted_by=?,granted_at=UTC_TIMESTAMP(6),"
                    + "row_version=row_version+1 WHERE organization_id=? AND employee_id=?",
                    actor.id(), actor.organizationId(), employeeId);
        }
        audit(actor, employeeId, "grant");
        bump(actor);
        return Map.of("employeeId", employeeId, "active", true, "displayName", s(employee, "displayName"));
    }

    public Map<String,Object> revoke(Actor actor, String employeeId) {
        requireAdmin(actor);
        var existing = db.find("SELECT * FROM hr_access_grants WHERE organization_id=? AND employee_id=? AND active=1",
                actor.organizationId(), employeeId);
        if (existing == null) throw new ApiException(404, "GRANT_NOT_FOUND", "人事访问授权不存在或已撤销");
        db.update("UPDATE hr_access_grants SET active=0,revoked_by=?,revoked_at=UTC_TIMESTAMP(6),row_version=row_version+1 "
                + "WHERE organization_id=? AND employee_id=?", actor.id(), actor.organizationId(), employeeId);
        audit(actor, employeeId, "revoke");
        bump(actor);
        return Map.of("employeeId", employeeId, "active", false, "revoked", true);
    }

    private void audit(Actor actor, String employeeId, String action) {
        db.update("INSERT INTO hr_access_audit(id,organization_id,employee_id,action,actor_id) VALUES(?,?,?,?,?)",
                Db.id(), actor.organizationId(), employeeId, action, actor.id());
    }

    private void bump(Actor actor) {
        db.update("UPDATE organizations SET hr_access_version=hr_access_version+1 WHERE id=?", actor.organizationId());
    }

    private static void requireAdmin(Actor actor) {
        if (!actor.administrator()) throw new ApiException(403, "FORBIDDEN", "需要独立管理员身份");
    }
}
