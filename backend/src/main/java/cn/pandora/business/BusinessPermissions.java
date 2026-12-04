package cn.pandora.business;

import cn.pandora.auth.Access;
import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import org.springframework.stereotype.Service;

import java.util.*;
import java.util.stream.Collectors;

import static cn.pandora.common.Db.n;
import static cn.pandora.common.Db.s;

/** Current functional customer/business authority, always scoped by the company and customer set. */
@Service
public class BusinessPermissions {
    public static final String CUSTOMER_READ = "customer_read";
    public static final String CUSTOMER_WRITE = "customer_write";
    public static final String BUSINESS_WRITE = "business_write";
    public static final String EMPLOYEE_STATS = "employee_stats";
    public static final List<String> PERMISSIONS = List.of(CUSTOMER_READ, CUSTOMER_WRITE, BUSINESS_WRITE, EMPLOYEE_STATS);
    private static final Set<String> PERMISSION_SET = Set.copyOf(PERMISSIONS);

    private final Db db;
    private final Access access;

    public BusinessPermissions(Db db, Access access) {
        this.db = db;
        this.access = access;
    }

    public record Scope(boolean all, Set<String> customerIds) {
        public boolean covers(String customerId) { return all || customerIds.contains(customerId); }
        public boolean coversAll(Collection<String> ids) { return all || customerIds.containsAll(ids); }
    }

    public record Grant(String permission, String scopeType, Set<String> customerIds) {}

    public record Summary(boolean founder, boolean entryVisible, Map<String,Grant> permissions) {
        public Grant grant(String permission) { return permissions.get(permission); }
    }

    public boolean founder(Actor actor) {
        if (actor == null || !actor.business() || !"founder".equals(actor.role())) return false;
        var organization = db.find("SELECT founder_employee_id FROM organizations WHERE id=?", actor.organizationId());
        return organization != null && actor.id().equals(s(organization, "founderEmployeeId"));
    }

    public void requireFounder(Actor actor) {
        if (!founder(actor)) throw new ApiException(403, "FOUNDER_REQUIRED", "只有本公司固定创始人可以维护业务授权");
    }

    public Summary summary(Actor actor) {
        if (actor == null || !actor.business())
            return new Summary(false, false, Map.of());
        if (founder(actor)) {
            Map<String,Grant> all = new LinkedHashMap<>();
            for (String permission : PERMISSIONS) all.put(permission, new Grant(permission, "all", Set.of()));
            return new Summary(true, true, all);
        }
        Map<String,Grant> grants = new LinkedHashMap<>();
        for (var row : db.list("SELECT permission_code,scope_type FROM customer_business_grants WHERE organization_id=? AND employee_id=?",
                actor.organizationId(), actor.id())) {
            String permission = s(row, "permissionCode");
            if (!PERMISSION_SET.contains(permission)) continue;
            Set<String> customers = new LinkedHashSet<>();
            if ("selected".equals(s(row, "scopeType"))) {
                for (var scope : db.list("SELECT customer_id FROM customer_business_grant_customers WHERE organization_id=? AND employee_id=? AND permission_code=?",
                        actor.organizationId(), actor.id(), permission))
                    customers.add(s(scope, "customerId"));
                if (customers.isEmpty()) continue;
            }
            grants.put(permission, new Grant(permission, s(row, "scopeType"), Collections.unmodifiableSet(customers)));
        }
        return new Summary(false, !grants.isEmpty(), grants);
    }

    public Scope customerReadScope(Actor actor) {
        if (founder(actor)) return new Scope(true, Set.of());
        Set<String> ids = new LinkedHashSet<>();
        boolean all = false;
        for (String permission : List.of(CUSTOMER_READ, CUSTOMER_WRITE)) {
            Grant grant = summary(actor).grant(permission);
            if (grant == null) continue;
            if ("all".equals(grant.scopeType())) { all = true; continue; }
            ids.addAll(grant.customerIds());
        }
        return new Scope(all, Collections.unmodifiableSet(ids));
    }

    public Scope customerWriteScope(Actor actor) {
        if (founder(actor)) return new Scope(true, Set.of());
        Grant grant = summary(actor).grant(CUSTOMER_WRITE);
        return grant == null ? new Scope(false, Set.of())
                : new Scope("all".equals(grant.scopeType()), grant.customerIds());
    }

    public Scope businessWriteScope(Actor actor) {
        if (founder(actor)) return new Scope(true, Set.of());
        Grant grant = summary(actor).grant(BUSINESS_WRITE);
        return grant == null ? new Scope(false, Set.of())
                : new Scope("all".equals(grant.scopeType()), grant.customerIds());
    }

    public boolean canReadBusiness(Actor actor) {
        if (founder(actor)) return true;
        Summary summary = summary(actor);
        return summary.grant(CUSTOMER_READ) != null || summary.grant(CUSTOMER_WRITE) != null
                || summary.grant(BUSINESS_WRITE) != null;
    }

    public Scope businessVisibilityScope(Actor actor) {
        if (founder(actor)) return new Scope(true, Set.of());
        Scope read = customerReadScope(actor);
        Grant business = summary(actor).grant(BUSINESS_WRITE);
        if (read.all()) return read;
        if (business == null) return read;
        if ("all".equals(business.scopeType())) return new Scope(true, Set.of());
        Set<String> ids = new LinkedHashSet<>(read.customerIds());
        ids.addAll(business.customerIds());
        return new Scope(false, Collections.unmodifiableSet(ids));
    }

    public void requireCustomerRead(Actor actor, String customerId) {
        if (!customerReadScope(actor).covers(customerId))
            throw new ApiException(404, "CUSTOMER_NOT_FOUND", "客户不存在或无权查看");
    }

    public void requireCustomerWrite(Actor actor, String customerId) {
        if (!customerWriteScope(actor).covers(customerId))
            throw new ApiException(403, "FORBIDDEN", "当前账号无权维护该客户");
    }

    public void requireCustomerCreate(Actor actor) {
        Scope scope = customerWriteScope(actor);
        if (!scope.all()) throw new ApiException(403, "CUSTOMER_SCOPE_REQUIRED", "新建客户需要全客户维护权限");
    }

    public void requireBusinessWrite(Actor actor, Collection<String> customerIds) {
        Scope scope = businessWriteScope(actor);
        if (customerIds == null || customerIds.isEmpty())
            throw new ApiException(400, "INVALID_INPUT", "业务记录至少关联一个客户");
        if (!scope.coversAll(customerIds))
            throw new ApiException(403, "FORBIDDEN", "业务记录超出当前业务维护范围");
    }

    public void requireStats(Actor actor) {
        if (!founder(actor) && summary(actor).grant(EMPLOYEE_STATS) == null)
            throw new ApiException(403, "FORBIDDEN", "当前账号无员工业务统计权限");
    }

    public void requireBusinessView(Actor actor) {
        if (!canReadBusiness(actor)) throw new ApiException(403, "FORBIDDEN", "当前账号无客户与业务访问权限");
    }

    public Map<String,Object> serialize(Summary summary) {
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("founder", summary.founder());
        result.put("entryVisible", summary.entryVisible());
        Map<String,Object> permissions = new LinkedHashMap<>();
        for (String permission : PERMISSIONS) {
            Grant grant = summary.grant(permission);
            Map<String,Object> row = new LinkedHashMap<>();
            row.put("granted", grant != null);
            row.put("scopeType", grant == null ? null : grant.scopeType());
            row.put("customerIds", grant == null ? List.of() : new ArrayList<>(grant.customerIds()));
            permissions.put(permission, row);
        }
        result.put("permissions", permissions);
        return result;
    }

    public Map<String,Object> grants(Actor actor) {
        requireFounder(actor);
        List<Map<String,Object>> grants = new ArrayList<>();
        for (var grant : db.list("SELECT g.employee_id,g.permission_code,g.scope_type,g.updated_at,u.display_name,"
                + "d.name AS department_name,t.name AS team_name FROM customer_business_grants g "
                + "JOIN users u ON u.organization_id=g.organization_id AND u.id=g.employee_id "
                + "LEFT JOIN employee_placements p ON p.organization_id=u.organization_id AND p.employee_id=u.id "
                + "LEFT JOIN departments d ON d.organization_id=p.organization_id AND d.id=p.department_id "
                + "LEFT JOIN teams t ON t.organization_id=p.organization_id AND t.id=p.team_id "
                + "WHERE g.organization_id=? ORDER BY u.display_name,g.permission_code", actor.organizationId())) {
            Map<String,Object> row = new LinkedHashMap<>(grant);
            row.put("customerIds", db.list("SELECT customer_id FROM customer_business_grant_customers WHERE organization_id=? AND employee_id=? AND permission_code=?",
                    actor.organizationId(), s(grant, "employeeId"), s(grant, "permissionCode")).stream()
                    .map(value -> s(value, "customerId")).toList());
            grants.add(row);
        }
        List<Map<String,Object>> employees = db.list("SELECT u.id,u.display_name,d.name AS department_name,t.name AS team_name,pn.name AS position_name "
                + "FROM users u JOIN principals p ON p.organization_id=u.organization_id AND p.id=u.id AND p.account_type='employee' "
                + "LEFT JOIN employee_placements ep ON ep.organization_id=u.organization_id AND ep.employee_id=u.id "
                + "LEFT JOIN departments d ON d.organization_id=ep.organization_id AND d.id=ep.department_id "
                + "LEFT JOIN teams t ON t.organization_id=ep.organization_id AND t.id=ep.team_id "
                + "LEFT JOIN positions pn ON pn.organization_id=ep.organization_id AND pn.id=ep.position_id "
                + "WHERE u.organization_id=? AND u.active=1 AND p.active=1 ORDER BY u.display_name,u.id", actor.organizationId())
                .stream().map(row -> {
                    Map<String,Object> item = new LinkedHashMap<>(row);
                    item.put("accountType", "employee");
                    return item;
                }).toList();
        List<Map<String,Object>> customers = db.list("SELECT id,name,kind FROM customers WHERE organization_id=? ORDER BY name,id",
                actor.organizationId());
        return Map.of("items", grants, "employees", employees, "customers", customers);
    }

    public Map<String,Object> putGrant(Actor actor, String employeeId, String permission, String scopeType, Collection<String> requestedCustomers) {
        requireFounder(actor);
        if (!PERMISSION_SET.contains(permission)) throw invalid("权限类型无效");
        requireActiveEmployee(actor, employeeId);
        String scope = scopeType == null ? "all" : scopeType;
        if (EMPLOYEE_STATS.equals(permission)) {
            if (!"all".equals(scope)) throw invalid("统计权限不绑定客户范围");
            requestedCustomers = List.of();
        } else if (!Set.of("all","selected").contains(scope)) {
            throw invalid("授权范围无效");
        }
        LinkedHashSet<String> customers = new LinkedHashSet<>();
        if (requestedCustomers != null) for (String id : requestedCustomers) if (id != null && !id.isBlank()) customers.add(id);
        if ("selected".equals(scope) && customers.isEmpty()) throw invalid("请选择至少一个客户");
        if (!"selected".equals(scope)) customers.clear();
        for (String customer : customers) {
            if (db.find("SELECT id FROM customers WHERE organization_id=? AND id=?", actor.organizationId(), customer) == null)
                throw invalid("所选客户不存在");
        }
        db.update("INSERT INTO customer_business_grants(organization_id,employee_id,permission_code,scope_type,granted_by,row_version) "
                        + "VALUES(?,?,?,?,?,1) ON DUPLICATE KEY UPDATE scope_type=VALUES(scope_type),granted_by=VALUES(granted_by),"
                        + "updated_at=UTC_TIMESTAMP(6),row_version=row_version+1",
                actor.organizationId(), employeeId, permission, scope, actor.id());
        db.update("DELETE FROM customer_business_grant_customers WHERE organization_id=? AND employee_id=? AND permission_code=?",
                actor.organizationId(), employeeId, permission);
        for (String customer : customers) {
            db.update("INSERT INTO customer_business_grant_customers(organization_id,employee_id,permission_code,customer_id) VALUES(?,?,?,?)",
                    actor.organizationId(), employeeId, permission, customer);
        }
        db.update("INSERT INTO customer_business_grant_audit(id,organization_id,employee_id,permission_code,action,scope_type,customer_ids_json,actor_id) VALUES(?,?,?,?,?,?,?,?)",
                Db.id(), actor.organizationId(), employeeId, permission, "grant", scope,
                db.json(new ArrayList<>(customers)), actor.id());
        bump(actor);
        return grantResult(actor, employeeId, permission);
    }

    public Map<String,Object> revokeGrant(Actor actor, String employeeId, String permission) {
        requireFounder(actor);
        if (!PERMISSION_SET.contains(permission)) throw invalid("权限类型无效");
        var existing = db.find("SELECT * FROM customer_business_grants WHERE organization_id=? AND employee_id=? AND permission_code=?",
                actor.organizationId(), employeeId, permission);
        if (existing == null) throw new ApiException(404, "GRANT_NOT_FOUND", "授权不存在或已撤销");
        db.update("DELETE FROM customer_business_grant_customers WHERE organization_id=? AND employee_id=? AND permission_code=?",
                actor.organizationId(), employeeId, permission);
        db.update("DELETE FROM customer_business_grants WHERE organization_id=? AND employee_id=? AND permission_code=?",
                actor.organizationId(), employeeId, permission);
        db.update("INSERT INTO customer_business_grant_audit(id,organization_id,employee_id,permission_code,action,scope_type,customer_ids_json,actor_id) VALUES(?,?,?,?,?,?,?,?)",
                Db.id(), actor.organizationId(), employeeId, permission, "revoke", s(existing, "scopeType"), db.json(List.of()), actor.id());
        bump(actor);
        return Map.of("employeeId", employeeId, "permission", permission, "revoked", true);
    }

    private Map<String,Object> grantResult(Actor actor, String employeeId, String permission) {
        Summary target = summary(actor.id().equals(employeeId) ? actor : targetActor(actor, employeeId));
        Grant grant = target.grant(permission);
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("employeeId", employeeId);
        result.put("permission", permission);
        result.put("scopeType", grant == null ? null : grant.scopeType());
        result.put("customerIds", grant == null ? List.of() : new ArrayList<>(grant.customerIds()));
        result.put("updated", grant != null);
        return result;
    }

    private Actor targetActor(Actor founder, String employeeId) {
        var account = db.find("SELECT u.*,'employee' AS account_type FROM users u JOIN principals p "
                + "ON p.organization_id=u.organization_id AND p.id=u.id AND p.account_type='employee' "
                + "WHERE u.organization_id=? AND u.id=? AND u.active=1 AND p.active=1", founder.organizationId(), employeeId);
        if (account == null) throw new ApiException(404, "EMPLOYEE_NOT_FOUND", "员工不存在或已停用");
        return access.actor(account);
    }

    private void requireActiveEmployee(Actor actor, String employeeId) {
        if (employeeId == null || employeeId.isBlank()) throw invalid("请选择员工");
        var employee = db.find("SELECT u.id FROM users u JOIN principals p ON p.organization_id=u.organization_id AND p.id=u.id "
                + "AND p.account_type='employee' WHERE u.organization_id=? AND u.id=? AND u.active=1 AND p.active=1",
                actor.organizationId(), employeeId);
        if (employee == null) throw new ApiException(404, "EMPLOYEE_NOT_FOUND", "员工不存在或已停用");
    }

    private void bump(Actor actor) {
        db.update("UPDATE organizations SET customer_business_version=customer_business_version+1 WHERE id=?", actor.organizationId());
    }

    private static ApiException invalid(String message) {
        return new ApiException(400, "INVALID_INPUT", message);
    }
}
