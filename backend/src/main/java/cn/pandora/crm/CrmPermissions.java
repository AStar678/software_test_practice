package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.sql.Timestamp;
import java.time.Clock;
import java.time.Instant;
import java.time.OffsetDateTime;
import java.time.format.DateTimeParseException;
import java.util.*;

import static cn.pandora.common.Db.n;
import static cn.pandora.common.Db.s;

/**
 * Time-limited CRM authority. Every check runs against the current database clock value, so an
 * existing session immediately loses or gains a permission at its effective/expiry boundary. The
 * founder always owns the whole company, including management of other employees' grants.
 */
@Service
public class CrmPermissions {
    public static final String PROFILE = "profile";
    public static final String CONTACT = "contact";
    public static final String SOURCE = "source";
    public static final String REPORT = "report";
    /** Independent customer-link category: read a task link, add a link, or remove one. */
    public static final String TASK_LINK = "task_link";
    public static final String CUSTOMER_TASK = "customer_task";
    public static final String FOLLOW_UP = "follow_up";

    public static final String READ = "read";
    public static final String CREATE = "create";
    public static final String UPDATE = "update";
    public static final String DELETE = "delete";

    /** Profile fields that may be written or read as ordinary customer data. */
    public static final List<String> PROFILE_FIELDS = List.of("kind", "name", "phone", "email", "profileSource", "remarks");
    /** Profile fields that may be separately read, including the immutable creation time. */
    public static final List<String> PROFILE_READ_FIELDS = List.of("kind", "name", "phone", "email", "profileSource", "remarks", "createdAt");
    public static final List<String> PROFILE_GRANT_FIELDS = PROFILE_READ_FIELDS;
    public static final List<String> CONTACT_FIELDS = List.of("name", "title", "phone", "email");
    private static final Set<String> PROFILE_FIELD_SET = Set.copyOf(PROFILE_FIELDS);
    private static final Set<String> PROFILE_GRANT_FIELD_SET = Set.copyOf(PROFILE_GRANT_FIELDS);
    private static final Set<String> CONTACT_FIELD_SET = Set.copyOf(CONTACT_FIELDS);
    private static final Set<String> CATEGORIES = Set.of(PROFILE, CONTACT, SOURCE, CUSTOMER_TASK, FOLLOW_UP);
    private static final Set<String> ACTIONS = Set.of(READ, CREATE, UPDATE, DELETE);
    private static final String CURRENT_NAME_COVERAGE = """
            EXISTS (SELECT 1 FROM crm_field_grants n
                WHERE n.organization_id=g.organization_id AND n.employee_id=g.employee_id
                AND n.category='profile' AND n.action='read' AND (n.field_key='' OR n.field_key='name')
                AND n.effective_from<=? AND (n.expires_at IS NULL OR n.expires_at>?)
                AND (n.customer_id IS NULL OR n.customer_id=g.customer_id))
            """;

    public record Scope(boolean all, Set<String> customerIds) {
        public boolean covers(String customerId) {
            return all || (customerId != null && customerIds.contains(customerId));
        }
    }

    private final Db db;
    private final CrmCatalog catalog;
    private final Clock clock;

    public CrmPermissions(Db db, CrmCatalog catalog, Clock clock) {
        this.db = db;
        this.catalog = catalog;
        this.clock = clock;
    }

    public Instant now() {
        return clock.instant();
    }

    public boolean founder(Actor actor) {
        if (actor == null || !actor.business() || !"founder".equals(actor.role())) return false;
        var organization = db.find("SELECT founder_employee_id FROM organizations WHERE id=?", actor.organizationId());
        return organization != null && actor.id().equals(s(organization, "founderEmployeeId"));
    }

    public void requireFounder(Actor actor) {
        if (!founder(actor)) throw new ApiException(403, "FOUNDER_REQUIRED", "只有本公司固定创始人可以维护客户授权");
    }

    /** PC import is the administrator's only CRM authority. */
    public void requireImportOperator(Actor actor) {
        if (actor == null || !actor.administrator())
            throw new ApiException(403, "FORBIDDEN", "当前账号无权导入客户数据");
    }

    public void requireEmployee(Actor actor) {
        if (actor == null || !actor.business())
            throw new ApiException(403, "BUSINESS_ROLE_REQUIRED", "当前账号不能访问客户管理");
    }

    public boolean entryVisible(Actor actor) {
        if (founder(actor)) return true;
        if (actor == null || !actor.business()) return false;
        Scope scope = customerReadScope(actor);
        return scope.all() || !scope.customerIds().isEmpty();
    }

    public boolean reportAllowed(Actor actor) {
        return false;
    }

    public Scope customerReadScope(Actor actor) {
        if (founder(actor)) return new Scope(true, Set.of());
        if (actor == null || !actor.business()) return new Scope(false, Set.of());
        Timestamp at = Timestamp.from(now());
        boolean all = db.find("SELECT 1 FROM crm_field_grants WHERE organization_id=? AND employee_id=? "
                        + "AND category='profile' AND (field_key='' OR field_key='name') AND action='read' "
                        + "AND customer_id IS NULL AND effective_from<=? AND (expires_at IS NULL OR expires_at>?) LIMIT 1",
                actor.organizationId(), actor.id(), at, at) != null;
        if (all) return new Scope(true, Set.of());
        Set<String> ids = new LinkedHashSet<>();
        for (var row : db.list("SELECT DISTINCT customer_id FROM crm_field_grants WHERE organization_id=? AND employee_id=? "
                        + "AND category='profile' AND (field_key='' OR field_key='name') AND action='read' "
                        + "AND customer_id IS NOT NULL AND effective_from<=? AND (expires_at IS NULL OR expires_at>?)",
                actor.organizationId(), actor.id(), at, at)) ids.add(s(row, "customerId"));
        return new Scope(false, Collections.unmodifiableSet(ids));
    }

    /** Current, active customer-data authority of any kind (used to fence idempotent replays). */
    public boolean hasAnyGrant(Actor actor, String customerId) {
        if (founder(actor)) return true;
        if (actor == null || !actor.business()) return false;
        Timestamp at = Timestamp.from(now());
        return db.find("SELECT 1 FROM crm_field_grants WHERE organization_id=? AND employee_id=? "
                        + "AND (category IN ('profile','contact','source') AND action='read' OR category='follow_up' AND action='create') "
                        + "AND (category<>'source' OR source_key='store') "
                        + "AND (customer_id IS NULL OR customer_id=?) "
                        + "AND effective_from<=? AND (expires_at IS NULL OR expires_at>?) LIMIT 1",
                actor.organizationId(), actor.id(), customerId, at, at) != null;
    }

    /**
     * The customer name is the separately granted required field for browsing. A grant on an order
     * value or a contact field never by itself opens the customer page. Grant submission rejects
     * missing name coverage, and every read re-checks it for the grant's own scope.
     */
    public boolean nameReadable(Actor actor, String customerId) {
        if (founder(actor)) return true;
        if (actor == null || !actor.business()) return false;
        return nameReadable(actor.organizationId(), actor.id(), customerId);
    }

    /**
     * Null means every field of the category/source is readable, which happens when the founder
     * reads (all authority) or a collection-level read grant was issued for that card. Otherwise the
     * returned set only names the explicitly granted fields.
     */
    public Set<String> readableFields(Actor actor, String customerId, String category, String sourceKey) {
        if (founder(actor)) return null;
        if (actor == null || !actor.business()) return Set.of();
        if (SOURCE.equals(category) && !CrmCatalog.STORE.equals(sourceKey)) return Set.of();
        if (!nameReadable(actor, customerId)) return Set.of();
        Timestamp at = Timestamp.from(now());
        boolean profile = PROFILE.equals(category);
        String coverage = profile
                ? " AND (field_key='' OR field_key='name' OR " + CURRENT_NAME_COVERAGE + ")"
                : " AND " + CURRENT_NAME_COVERAGE;
        List<Object> args = new ArrayList<>(List.of(actor.organizationId(), actor.id(), category,
                sourceKey == null ? "" : sourceKey, customerId, at, at, at, at));
        Set<String> fields = new LinkedHashSet<>();
        for (var row : db.list("SELECT field_key FROM crm_field_grants g WHERE organization_id=? AND employee_id=? "
                        + "AND category=? AND source_key=? AND action='read' AND (customer_id IS NULL OR customer_id=?) "
                        + "AND effective_from<=? AND (expires_at IS NULL OR expires_at>?)" + coverage,
                args.toArray())) {
            String key = s(row, "fieldKey");
            if (key == null || key.isEmpty()) return null;
            if (SOURCE.equals(category) && !CrmCatalog.GRANTABLE_STORE_FIELD_SET.contains(key)) continue;
            fields.add(key);
        }
        return Collections.unmodifiableSet(fields);
    }

    public boolean canReadField(Actor actor, String customerId, String category, String sourceKey, String fieldKey) {
        if (founder(actor)) return true;
        if (SOURCE.equals(category) && (!CrmCatalog.STORE.equals(sourceKey)
                || !CrmCatalog.GRANTABLE_STORE_FIELD_SET.contains(fieldKey))) return false;
        return activeGrant(actor, customerId, category, sourceKey, fieldKey, READ, true) != null;
    }

    public boolean canCollection(Actor actor, String customerId, String category, String sourceKey, String action) {
        if (founder(actor)) return true;
        if (!READ.equals(action) && !(FOLLOW_UP.equals(category) && CREATE.equals(action))) return false;
        if (REPORT.equals(category) || TASK_LINK.equals(category)) return false;
        if (SOURCE.equals(category) && !CrmCatalog.STORE.equals(sourceKey)) return false;
        return activeGrant(actor, customerId, category, sourceKey, "", action, false) != null;
    }

    public void requireCollection(Actor actor, String customerId, String category, String sourceKey, String action) {
        requireEmployee(actor);
        if (!canCollection(actor, customerId, category, sourceKey, action))
            throw new ApiException(403, "FORBIDDEN", "当前账号无权执行该客户资料操作");
    }

    public void requireFieldWrite(Actor actor, String customerId, String category, String sourceKey, String fieldKey,
                                  boolean firstAssignment) {
        requireEmployee(actor);
        if (founder(actor)) return;
        throw new ApiException(403, "FORBIDDEN", "只有本公司固定创始人可以修改客户资料");
    }

    public void requireCompanyFieldCreate(Actor actor, String category, String fieldKey) {
        requireEmployee(actor);
        if (founder(actor)) return;
        throw new ApiException(403, "FORBIDDEN", "只有本公司固定创始人可以新建客户");
    }

    public void requireReport(Actor actor) {
        requireEmployee(actor);
        if (!reportAllowed(actor)) throw new ApiException(403, "FORBIDDEN", "当前账号无客户报表权限");
    }

    public void requireCustomerExists(Actor actor, String customerId) {
        if (db.find("SELECT id FROM customers WHERE organization_id=? AND id=?", actor.organizationId(), customerId) == null)
            throw new ApiException(404, "CUSTOMER_NOT_FOUND", "客户不存在或无权查看");
    }

    public void requireVisibleCustomer(Actor actor, String customerId) {
        if (!nameReadable(actor, customerId))
            throw new ApiException(404, "CUSTOMER_NOT_FOUND", "客户不存在或无权查看");
    }

    /** CRM full task projection needs both the customer name and the independent customer-task grant. */
    public boolean canSeeCustomerTask(Actor actor, String customerId) {
        if (founder(actor)) return true;
        if (actor == null || !actor.business() || customerId == null) return false;
        return nameReadable(actor, customerId)
                && activeGrant(actor, customerId, CUSTOMER_TASK, "", "", READ, false) != null;
    }

    public void requireCustomerTaskRead(Actor actor, String customerId) {
        requireEmployee(actor);
        if (!canSeeCustomerTask(actor, customerId))
            throw new ApiException(403, "CUSTOMER_TASK_READ_REQUIRED", "当前账号无权查看该客户的关联任务");
    }

    /** Task-detail/list projection needs both the customer name and the independent link read grant. */
    public boolean canSeeTaskLink(Actor actor, String customerId) {
        if (founder(actor)) return true;
        if (actor == null || !actor.business() || customerId == null) return false;
        return nameReadable(actor, customerId)
                && activeGrant(actor, customerId, TASK_LINK, "", "", READ, false) != null;
    }

    public void requireTaskLinkAdd(Actor actor, String customerId) {
        requireEmployee(actor);
        if (founder(actor)) return;
        if (!nameReadable(actor, customerId))
            throw new ApiException(403, "FORBIDDEN", "添加客户关联需要该客户的名称查看权");
        throw new ApiException(403, "FORBIDDEN", "只有本公司固定创始人可以关联客户任务");
    }

    public void requireTaskLinkRemove(Actor actor, String customerId) {
        requireEmployee(actor);
        if (founder(actor)) return;
        if (!nameReadable(actor, customerId))
            throw new ApiException(403, "FORBIDDEN", "解除客户关联需要该客户的名称查看权");
        throw new ApiException(403, "FORBIDDEN", "只有本公司固定创始人可以解除客户任务关联");
    }

    boolean canRemoveTaskLink(Actor actor, String customerId) {
        return founder(actor);
    }

    /** Replace requires removing the old customer and adding the new one in the same command. */
    public void requireTaskLinkChange(Actor actor, String oldCustomerId, String newCustomerId) {
        if (Objects.equals(oldCustomerId, newCustomerId)) return;
        if (oldCustomerId != null) requireTaskLinkRemove(actor, oldCustomerId);
        if (newCustomerId != null) requireTaskLinkAdd(actor, newCustomerId);
    }

    /**
     * Approval-time re-check against the applicant's current authority. A lost grant rejects the whole
     * publication before any request/version/task row is written.
     */
    public void requireApplicantTaskLinkChange(Actor applicant, String oldCustomerId, String newCustomerId) {
        if (applicant == null || Objects.equals(oldCustomerId, newCustomerId)) return;
        if (founder(applicant)) return;
        throw new ApiException(409, "CUSTOMER_LINK_PERMISSION_LOST", "申请人的客户关联权限已失效，申请未生效");
    }

    private boolean grantFor(String organizationId, String employeeId, String customerId, String category,
                             String sourceKey, String fieldKey, String action) {
        Timestamp at = Timestamp.from(now());
        return db.find("SELECT 1 FROM crm_field_grants WHERE organization_id=? AND employee_id=? AND category=? "
                        + "AND source_key=? AND field_key=? AND action=? AND (customer_id IS NULL OR customer_id=?) "
                        + "AND effective_from<=? AND (expires_at IS NULL OR expires_at>?) LIMIT 1",
                organizationId, employeeId, category, sourceKey, fieldKey, action, customerId, at, at) != null;
    }

    public Map<String,Object> summary(Actor actor) {
        Map<String,Object> result = new LinkedHashMap<>();
        boolean founder = founder(actor);
        result.put("founder", founder);
        result.put("entryVisible", entryVisible(actor));
        result.put("report", reportAllowed(actor));
        Scope scope = customerReadScope(actor);
        Map<String,Object> customerScope = new LinkedHashMap<>();
        customerScope.put("all", scope.all());
        customerScope.put("customerIds", new ArrayList<>(scope.customerIds()));
        result.put("customerScope", customerScope);
        List<Map<String,Object>> grants = new ArrayList<>();
        List<Map<String,Object>> taskLinkGrants = new ArrayList<>();
        Instant nextExpiry = null;
        if (actor != null && actor.business()) {
            Timestamp at = Timestamp.from(now());
            for (var row : db.list("SELECT * FROM crm_field_grants WHERE organization_id=? AND employee_id=? "
                            + "AND category<>'report' "
                            + "AND NOT (category='profile' AND field_key='serviceNeed') "
                            + "AND effective_from<=? AND (expires_at IS NULL OR expires_at>?) "
                            + "ORDER BY category,source_key,field_key,action",
                    actor.organizationId(), actor.id(), at, at)) {
                if (!usableGrant(row)) continue;
                if (TASK_LINK.equals(s(row, "category"))) taskLinkGrants.add(serializeGrant(row));
                else grants.add(serializeGrant(row));
                if (row.get("expiresAt") != null) {
                    Instant expiry = Instant.parse(s(row, "expiresAt"));
                    if (nextExpiry == null || expiry.isBefore(nextExpiry)) nextExpiry = expiry;
                }
            }
        }
        result.put("grants", grants);
        // The ordinary task form still consumes this legacy category. It stays out of the CRM
        // grant catalogue and is served separately so CRM lists cannot add or revoke it.
        result.put("taskLinkGrants", taskLinkGrants);
        result.put("serverNow", now().toString());
        result.put("nextGrantExpiry", nextExpiry == null ? null : nextExpiry.toString());
        Map<String,Object> categories = new LinkedHashMap<>();
        categories.put(PROFILE, profileFields());
        categories.put(CONTACT, contactFields());
        categories.put(SOURCE, sources(actor));
        categories.put(CUSTOMER_TASK, List.of(field("task", "查看客户任务")));
        categories.put(FOLLOW_UP, List.of(field("log", "客户跟进日志")));
        result.put("categories", categories);
        return result;
    }

    public Map<String,Object> grants(Actor actor) {
        return grants(actor, Map.of());
    }

    public Map<String,Object> grants(Actor actor, Map<String,String> filters) {
        requireFounder(actor);
        Timestamp at = Timestamp.from(now());
        String employeeId = optional(filters.get("employeeId"), 36);
        String customerId = optional(filters.get("customerId"), 36);
        boolean activeOnly = "true".equals(filters.get("activeOnly"));
        StringBuilder sql = new StringBuilder(
                "SELECT g.*,CASE WHEN g.effective_from<=? AND (g.expires_at IS NULL OR g.expires_at>?) "
                + "AND (g.action='read' OR (g.category='follow_up' AND g.action='create')) "
                + "AND ((g.category='profile' AND g.action='read' AND (g.field_key='' OR g.field_key='name')) OR "
                + CURRENT_NAME_COVERAGE + ") THEN 1 ELSE 0 END AS active,"
                + "u.display_name AS employee_name,c.name AS customer_name FROM crm_field_grants g "
                + "JOIN users u ON u.organization_id=g.organization_id AND u.id=g.employee_id "
                + "LEFT JOIN customers c ON c.organization_id=g.organization_id AND c.id=g.customer_id "
                + "WHERE g.organization_id=? AND g.category NOT IN ('report','task_link') "
                + "AND NOT (g.category='profile' AND g.field_key='serviceNeed')");
        List<Object> args = new ArrayList<>(List.of(at, at, at, at, actor.organizationId()));
        if (employeeId != null) { sql.append(" AND g.employee_id=?"); args.add(employeeId); }
        if (customerId != null) { sql.append(" AND (g.customer_id IS NULL OR g.customer_id=?)"); args.add(customerId); }
        if (activeOnly) sql.append(" AND u.active=1 AND EXISTS (SELECT 1 FROM principals p "
                + "WHERE p.organization_id=u.organization_id AND p.id=u.id AND p.active=1 AND p.account_type='employee')"
                + " AND g.effective_from<=? AND (g.expires_at IS NULL OR g.expires_at>?)");
        if (activeOnly) { args.add(at); args.add(at); }
        sql.append(" ORDER BY u.display_name,g.category,g.source_key,g.field_key,g.action");
        List<Map<String,Object>> items = new ArrayList<>();
        for (var row : db.list(sql.toString(), args.toArray())) {
            Object activeValue = row.get("active");
            boolean active = Boolean.TRUE.equals(activeValue)
                    || activeValue instanceof Number number && number.intValue() == 1;
            if (activeOnly && !active) continue;
            if (!usableGrant(row)) continue;
            Map<String,Object> item = serializeGrant(row);
            item.put("employeeName", s(row, "employeeName"));
            item.put("customerName", s(row, "customerName"));
            item.put("active", active);
            items.add(item);
        }
        List<Map<String,Object>> employees = db.list("SELECT u.id,u.display_name,d.name AS department_name,t.name AS team_name,"
                + "pn.name AS position_name FROM users u JOIN principals p ON p.organization_id=u.organization_id "
                + "AND p.id=u.id AND p.account_type='employee' "
                + "LEFT JOIN employee_placements ep ON ep.organization_id=u.organization_id AND ep.employee_id=u.id "
                + "LEFT JOIN departments d ON d.organization_id=ep.organization_id AND d.id=ep.department_id "
                + "LEFT JOIN teams t ON t.organization_id=ep.organization_id AND t.id=ep.team_id "
                + "LEFT JOIN positions pn ON pn.organization_id=ep.organization_id AND pn.id=ep.position_id "
                + "WHERE u.organization_id=? AND u.active=1 AND p.active=1 ORDER BY u.display_name,u.id",
                actor.organizationId());
        List<Map<String,Object>> customers = db.list("SELECT id,name,kind FROM customers WHERE organization_id=? "
                + "ORDER BY name,id", actor.organizationId());
        List<Map<String,Object>> audit = new ArrayList<>();
        for (var row : db.list("SELECT a.*,u.display_name AS employee_name,actor.display_name AS actor_name "
                        + "FROM crm_grant_audit a JOIN users u ON u.organization_id=a.organization_id AND u.id=a.employee_id "
                        + "LEFT JOIN users actor ON actor.organization_id=a.organization_id AND actor.id=a.actor_id "
                        + "WHERE a.organization_id=? ORDER BY a.created_at DESC,a.id DESC LIMIT 200", actor.organizationId())) {
            Map<String,Object> item = new LinkedHashMap<>(row);
            item.put("allCustomers", row.get("customerId") == null);
            audit.add(item);
        }
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("employees", employees);
        result.put("customers", customers);
        result.put("sources", sources(actor));
        result.put("profileFields", profileFields());
        result.put("contactFields", contactFields());
        result.put("items", items);
        result.put("serverNow", at.toInstant().toString());
        result.put("audit", audit);
        return result;
    }

    @Transactional
    public Map<String,Object> putGrants(Actor actor, Map<String,Object> input) {
        requireFounder(actor);
        allowed(input, Set.of("grants"));
        if (!(input.get("grants") instanceof List<?> grants) || grants.isEmpty() || grants.size() > 600)
            throw invalid("请选择授权项，单次最多提交 600 条授权");
        Instant defaultEffectiveFrom = now();
        List<Map<String,Object>> items = new ArrayList<>();
        Set<String> savedIds = new HashSet<>();
        for (Object item : grants) {
            if (!(item instanceof Map<?,?> values)) throw invalid("授权项格式无效");
            Map<String,Object> grant = new LinkedHashMap<>();
            for (var entry : values.entrySet()) grant.put(String.valueOf(entry.getKey()), entry.getValue());
            Map<String,Object> saved = putGrantInternal(actor, grant, defaultEffectiveFrom, false);
            if (saved != null) {
                if (!savedIds.add(s(saved, "id"))) throw invalid("同一授权项不能重复提交");
                items.add(saved);
            }
        }
        for (var item : items) requireNameCoverage(actor, item);
        return Map.of("items", items);
    }

    @Transactional
    public Map<String,Object> putGrant(Actor actor, Map<String,Object> input) {
        return putGrantInternal(actor, input, now(), true);
    }

    private Map<String,Object> putGrantInternal(Actor actor, Map<String,Object> input,
                                                Instant defaultEffectiveFrom, boolean validateCoverage) {
        requireFounder(actor);
        allowed(input, Set.of("employeeId", "customerId", "category", "sourceKey", "fieldKey", "action",
                "effectiveFrom", "expiresAt", "supplementName"));
        boolean supplementName = Boolean.TRUE.equals(input.get("supplementName"));
        String employeeId = required(input.get("employeeId"), "员工", 36);
        requireActiveEmployee(actor.organizationId(), employeeId);
        String category = required(input.get("category"), "资料类别", 16);
        if (!CATEGORIES.contains(category)) throw invalid("资料类别无效");
        String action = required(input.get("action"), "操作", 12);
        if (!ACTIONS.contains(action)) throw invalid("操作类型无效");
        if (!(READ.equals(action) || FOLLOW_UP.equals(category) && CREATE.equals(action)))
            throw invalid("当前仅可授予查看或新增跟进日志权限");
        String sourceKey = optional(input.get("sourceKey"), 48);
        String fieldKey = optional(input.get("fieldKey"), 64);
        String customerId = optional(input.get("customerId"), 36);
        if (customerId != null && db.find("SELECT id FROM customers WHERE organization_id=? AND id=?",
                actor.organizationId(), customerId) == null)
            throw new ApiException(404, "CUSTOMER_NOT_FOUND", "客户不存在");
        if (CUSTOMER_TASK.equals(category) || FOLLOW_UP.equals(category)) {
            if (CUSTOMER_TASK.equals(category) && !READ.equals(action)) throw invalid("客户任务仅可查看");
            if (sourceKey != null || fieldKey != null) throw invalid("该权限不绑定信息卡或字段");
        } else if (SOURCE.equals(category)) {
            if (!CrmCatalog.STORE.equals(sourceKey)) throw invalid("仅支持商城来源");
            if (fieldKey != null && !CrmCatalog.GRANTABLE_STORE_FIELD_SET.contains(fieldKey))
                throw invalid("商城字段不存在或不可授权");
        } else {
            if (sourceKey != null) throw invalid("基础资料和联系人权限不绑定信息卡");
            if (fieldKey != null) {
                Set<String> fields = PROFILE.equals(category) ? PROFILE_GRANT_FIELD_SET : CONTACT_FIELD_SET;
                if (!fields.contains(fieldKey)) throw invalid("字段不存在");
            }
        }
        if (fieldKey != null && DELETE.equals(action)) throw invalid("删除权限只能按记录集合授予");
        Instant effectiveFrom = instant(input.get("effectiveFrom"), "生效时间");
        if (effectiveFrom == null) effectiveFrom = defaultEffectiveFrom;
        Instant expiresAt = input.containsKey("expiresAt") ? instant(input.get("expiresAt"), "到期时间") : null;
        if (expiresAt != null && !expiresAt.isAfter(effectiveFrom)) throw invalid("到期时间必须晚于生效时间");
        if (supplementName && (!PROFILE.equals(category) || !"name".equals(fieldKey)
                || !READ.equals(action) || validateCoverage))
            throw invalid("同时授予名称查看权只能用于批量授权");
        if (supplementName && nameCovered(actor.organizationId(), employeeId, customerId, effectiveFrom, expiresAt))
            return null;
        var existing = db.find("SELECT id,row_version,effective_from,expires_at FROM crm_field_grants WHERE organization_id=? AND employee_id=? "
                        + "AND customer_id<=>? AND category=? AND source_key=? AND field_key=? AND action=?",
                actor.organizationId(), employeeId, customerId, category, sourceKey == null ? "" : sourceKey,
                fieldKey == null ? "" : fieldKey, action);
        if (supplementName && existing != null) {
            Instant oldFrom = Instant.parse(s(existing, "effectiveFrom"));
            String oldExpiry = s(existing, "expiresAt");
            Instant oldTo = oldExpiry == null ? null : Instant.parse(oldExpiry);
            // Existing active/future name authority must not be shortened or bridged across a gap.
            if (oldTo == null || oldTo.isAfter(defaultEffectiveFrom)) {
                if ((oldTo != null && oldTo.isBefore(effectiveFrom))
                        || (expiresAt != null && expiresAt.isBefore(oldFrom)))
                    throw invalid("名称授权存在不连续的有效期，请先调整名称授权");
                if (oldFrom.isBefore(effectiveFrom)) effectiveFrom = oldFrom;
                if (oldTo == null || expiresAt == null) expiresAt = null;
                else if (oldTo.isAfter(expiresAt)) expiresAt = oldTo;
            }
        }
        String id;
        if (existing == null) {
            id = Db.id();
            db.update("INSERT INTO crm_field_grants(id,organization_id,employee_id,customer_id,category,source_key,field_key,"
                            + "action,effective_from,expires_at,granted_by) VALUES(?,?,?,?,?,?,?,?,?,?,?)",
                    id, actor.organizationId(), employeeId, customerId, category,
                    sourceKey == null ? "" : sourceKey, fieldKey == null ? "" : fieldKey, action,
                    Timestamp.from(effectiveFrom), expiresAt == null ? null : Timestamp.from(expiresAt), actor.id());
        } else {
            id = s(existing, "id");
            db.update("UPDATE crm_field_grants SET effective_from=?,expires_at=?,granted_by=?,"
                            + "updated_at=UTC_TIMESTAMP(6),row_version=row_version+1 WHERE organization_id=? AND id=?",
                    Timestamp.from(effectiveFrom), expiresAt == null ? null : Timestamp.from(expiresAt), actor.id(),
                    actor.organizationId(), id);
        }
        db.update("INSERT INTO crm_grant_audit(id,organization_id,employee_id,customer_id,category,source_key,field_key,"
                        + "action,effective_from,expires_at,change_action,actor_id) VALUES(?,?,?,?,?,?,?,?,?,?,'grant',?)",
                Db.id(), actor.organizationId(), employeeId, customerId, category,
                sourceKey == null ? "" : sourceKey, fieldKey == null ? "" : fieldKey, action,
                Timestamp.from(effectiveFrom), expiresAt == null ? null : Timestamp.from(expiresAt), actor.id());
        bump(actor);
        Map<String,Object> result = new LinkedHashMap<>(serializeGrant(db.one(
                "SELECT * FROM crm_field_grants WHERE organization_id=? AND id=?", actor.organizationId(), id)));
        if (validateCoverage) requireNameCoverage(actor, result);
        return result;
    }

    /**
     * A customer-data grant is only effective while customer-name read authority continuously covers
     * the same employee, customer scope and whole validity period. Name grants of the same selected
     * customer and company-wide name grants may be combined; an uncovered gap or a finite name grant
     * over an indefinite dependent grant is rejected.
     */
    private void requireNameCoverage(Actor actor, Map<String,Object> grant) {
        String category = s(grant, "category");
        String fieldKey = s(grant, "fieldKey");
        String action = s(grant, "action");
        if (!grantNeedsName(category, fieldKey, action)) return;
        String customerId = s(grant, "customerId");
        Instant from = Instant.parse(s(grant, "effectiveFrom"));
        String expiresAt = s(grant, "expiresAt");
        Instant to = expiresAt == null ? null : Instant.parse(expiresAt);
        if (!nameCovered(actor.organizationId(), s(grant, "employeeId"), customerId, from, to))
            throw invalid("请同时授予覆盖同一客户范围和期限的客户名称查看权");
    }

    private static boolean grantNeedsName(String category, String fieldKey, String action) {
        if (!PROFILE.equals(category)) return true;
        boolean grantsName = READ.equals(action)
                && (fieldKey == null || fieldKey.isEmpty() || "name".equals(fieldKey));
        return !grantsName;
    }

    private boolean nameCovered(String organizationId, String employeeId, String customerId,
                                Instant from, Instant to) {
        StringBuilder sql = new StringBuilder(
                "SELECT effective_from,expires_at FROM crm_field_grants WHERE organization_id=? "
                + "AND employee_id=? AND category='profile' AND source_key='' AND action='read' "
                + "AND (field_key='' OR field_key='name') AND ");
        List<Object> args = new ArrayList<>(List.of(organizationId, employeeId));
        if (customerId == null) {
            sql.append("customer_id IS NULL");
        } else {
            sql.append("(customer_id IS NULL OR customer_id=?)");
            args.add(customerId);
        }
        sql.append(" ORDER BY effective_from,expires_at");
        Instant cursor = from;
        for (var row : db.list(sql.toString(), args.toArray())) {
            Instant start = Instant.parse(s(row, "effectiveFrom"));
            String expiry = s(row, "expiresAt");
            Instant end = expiry == null ? null : Instant.parse(expiry);
            if (end != null && !end.isAfter(cursor)) continue;
            if (start.isAfter(cursor)) {
                return to != null && !cursor.isBefore(to);
            }
            if (end == null) return true;
            if (end.isAfter(cursor)) cursor = end;
            if (to != null && !cursor.isBefore(to)) return true;
        }
        return false;
    }

    public Map<String,Object> revokeGrant(Actor actor, String grantId) {
        requireFounder(actor);
        var existing = db.find("SELECT * FROM crm_field_grants WHERE organization_id=? AND id=?",
                actor.organizationId(), grantId);
        if (existing == null) throw new ApiException(404, "GRANT_NOT_FOUND", "授权不存在或已撤回");
        if (REPORT.equals(s(existing, "category")) || TASK_LINK.equals(s(existing, "category")))
            throw new ApiException(404, "GRANT_NOT_FOUND", "授权不存在或已撤回");
        db.update("DELETE FROM crm_field_grants WHERE organization_id=? AND id=?", actor.organizationId(), grantId);
        db.update("INSERT INTO crm_grant_audit(id,organization_id,employee_id,customer_id,category,source_key,field_key,"
                        + "action,effective_from,expires_at,change_action,actor_id) VALUES(?,?,?,?,?,?,?,?,?,?,'revoke',?)",
                Db.id(), actor.organizationId(), s(existing, "employeeId"), s(existing, "customerId"),
                s(existing, "category"), s(existing, "sourceKey"), s(existing, "fieldKey"), s(existing, "action"),
                Timestamp.from(Instant.parse(s(existing, "effectiveFrom"))),
                existing.get("expiresAt") == null ? null : Timestamp.from(Instant.parse(s(existing, "expiresAt"))),
                actor.id());
        bump(actor);
        return Map.of("id", grantId, "revoked", true);
    }

    private Map<String,Object> activeGrant(Actor actor, String customerId, String category, String sourceKey,
                                           String fieldKey, String action, boolean collectionFallback) {
        if (actor == null || !actor.business()) return null;
        Timestamp at = Timestamp.from(now());
        String keyFilter = collectionFallback ? "AND (field_key='' OR field_key=?)" : "AND field_key=?";
        // The ordinary task link checks the linked customer's name separately.
        boolean needsCoverage = !TASK_LINK.equals(category) && grantNeedsName(category, fieldKey, action);
        String coverage = needsCoverage ? " AND " + CURRENT_NAME_COVERAGE : "";
        List<Object> args = new ArrayList<>(List.of(actor.organizationId(), actor.id(), category,
                sourceKey == null ? "" : sourceKey, fieldKey == null ? "" : fieldKey, action, customerId, at, at));
        if (needsCoverage) args.addAll(List.of(at, at));
        return db.find("SELECT * FROM crm_field_grants g WHERE organization_id=? AND employee_id=? AND category=? "
                        + "AND source_key=? " + keyFilter + " AND action=? AND (customer_id IS NULL OR customer_id=?) "
                        + "AND effective_from<=? AND (expires_at IS NULL OR expires_at>?)" + coverage + " LIMIT 1",
                args.toArray());
    }

    private boolean activeGrantExact(Actor actor, String customerId, String category, String sourceKey,
                                     String fieldKey, String action) {
        if (actor == null || !actor.business()) return false;
        return activeGrant(actor, customerId, category, sourceKey, fieldKey, action, false) != null;
    }

    private boolean canReadFieldFor(String organizationId, String employeeId, String customerId, String category,
                                    String sourceKey, String fieldKey) {
        Timestamp at = Timestamp.from(now());
        return db.find("SELECT 1 FROM crm_field_grants WHERE organization_id=? AND employee_id=? AND category=? "
                        + "AND source_key=? AND action='read' AND (field_key='' OR field_key=?) "
                        + "AND (customer_id IS NULL OR customer_id=?) AND effective_from<=? "
                        + "AND (expires_at IS NULL OR expires_at>?) LIMIT 1",
                organizationId, employeeId, category, sourceKey == null ? "" : sourceKey, fieldKey, customerId, at, at) != null;
    }

    private boolean nameReadable(String organizationId, String employeeId, String customerId) {
        Timestamp at = Timestamp.from(now());
        String scope = customerId == null ? "customer_id IS NULL" : "(customer_id IS NULL OR customer_id=?)";
        List<Object> args = new ArrayList<>(List.of(organizationId, employeeId));
        if (customerId != null) args.add(customerId);
        args.add(at); args.add(at);
        return db.find("SELECT 1 FROM crm_field_grants WHERE organization_id=? AND employee_id=? AND category='profile' "
                + "AND action='read' AND (field_key='' OR field_key='name') AND " + scope
                + " AND effective_from<=? AND (expires_at IS NULL OR expires_at>?) LIMIT 1",
                args.toArray()) != null;
    }

    private Map<String,Object> serializeGrant(Map<String,Object> row) {
        Map<String,Object> item = new LinkedHashMap<>();
        item.put("id", s(row, "id"));
        item.put("employeeId", s(row, "employeeId"));
        item.put("customerId", s(row, "customerId"));
        item.put("allCustomers", row.get("customerId") == null);
        item.put("category", s(row, "category"));
        item.put("sourceKey", s(row, "sourceKey"));
        item.put("fieldKey", s(row, "fieldKey"));
        item.put("collection", s(row, "fieldKey") == null || s(row, "fieldKey").isEmpty());
        item.put("action", s(row, "action"));
        item.put("effectiveFrom", s(row, "effectiveFrom"));
        item.put("expiresAt", s(row, "expiresAt"));
        item.put("updatedAt", s(row, "updatedAt"));
        return item;
    }

    private List<Map<String,Object>> sources(Actor actor) {
        List<Map<String,Object>> result = new ArrayList<>();
        if (actor == null) return result;
        for (var source : catalog.sources()) {
            if (!CrmCatalog.STORE.equals(source.key())) continue;
            List<CrmCatalog.Field> fields = catalog.fields(source.key()).stream()
                    .filter(field -> CrmCatalog.GRANTABLE_STORE_FIELD_SET.contains(field.key())).toList();
            Map<String,Object> serialized = new LinkedHashMap<>(catalog.serialize(source,
                    fields));
            result.add(serialized);
        }
        return result;
    }

    /** Defensive re-check for historical rows; migrations retire the same set. */
    private static boolean usableGrant(Map<String,Object> row) {
        String category = s(row, "category"), sourceKey = s(row, "sourceKey"), fieldKey = s(row, "fieldKey");
        String action = s(row, "action");
        if (REPORT.equals(category) || category == null) return false;
        if (TASK_LINK.equals(category))
            return READ.equals(action) && "".equals(sourceKey) && "".equals(fieldKey);
        if (SOURCE.equals(category))
            return READ.equals(action) && CrmCatalog.STORE.equals(sourceKey)
                    && (fieldKey == null || fieldKey.isEmpty()
                    || CrmCatalog.GRANTABLE_STORE_FIELD_SET.contains(fieldKey));
        if (CUSTOMER_TASK.equals(category))
            return READ.equals(action) && "".equals(sourceKey) && "".equals(fieldKey);
        if (FOLLOW_UP.equals(category))
            return (READ.equals(action) || CREATE.equals(action)) && "".equals(sourceKey) && "".equals(fieldKey);
        if (PROFILE.equals(category))
            return READ.equals(action) && "".equals(sourceKey)
                    && (fieldKey == null || fieldKey.isEmpty() || PROFILE_GRANT_FIELD_SET.contains(fieldKey));
        if (CONTACT.equals(category))
            return READ.equals(action) && "".equals(sourceKey)
                    && (fieldKey == null || fieldKey.isEmpty() || CONTACT_FIELD_SET.contains(fieldKey));
        return false;
    }

    private List<Map<String,Object>> profileFields() {
        return List.of(field("kind", "客户类型"), field("name", "客户名称"), field("phone", "联系电话"),
                field("email", "联系邮箱"), field("profileSource", "来源"), field("remarks", "备注"),
                field("createdAt", "创建时间"));
    }

    private List<Map<String,Object>> contactFields() {
        return List.of(field("name", "联系人姓名"), field("title", "联系人职务"), field("phone", "联系人电话"),
                field("email", "联系人邮箱"));
    }

    private static Map<String,Object> field(String key, String label) {
        Map<String,Object> item = new LinkedHashMap<>();
        item.put("key", key);
        item.put("label", label);
        return item;
    }

    private void requireActiveEmployee(String organizationId, String employeeId) {
        if (db.find("SELECT u.id FROM users u JOIN principals p ON p.organization_id=u.organization_id "
                        + "AND p.id=u.id AND p.account_type='employee' WHERE u.organization_id=? AND u.id=? "
                        + "AND u.active=1 AND p.active=1 FOR UPDATE", organizationId, employeeId) == null)
            throw new ApiException(404, "EMPLOYEE_NOT_FOUND", "员工不存在或已停用");
    }

    private void bump(Actor actor) {
        db.update("UPDATE organizations SET customer_business_version=customer_business_version+1,"
                + "customer_link_version=customer_link_version+1 WHERE id=?", actor.organizationId());
    }

    private static Instant instant(Object value, String label) {
        if (value == null) return null;
        String text = value.toString().strip();
        if (text.isEmpty()) return null;
        try {
            return OffsetDateTime.parse(text).toInstant();
        } catch (DateTimeParseException ignored) {
            try {
                return Instant.parse(text);
            } catch (DateTimeParseException error) {
                throw invalid(label + "格式不正确");
            }
        }
    }

    private static String required(Object value, String label, int max) {
        String text = value == null ? null : value.toString().strip();
        if (text == null || text.isEmpty()) throw invalid("请填写" + label);
        if (text.length() > max) throw invalid(label + "最多" + max + "字");
        return text;
    }

    private static String optional(Object value, int max) {
        if (value == null) return null;
        String text = value.toString().strip();
        if (text.isEmpty()) return null;
        if (text.length() > max) throw invalid("字段长度超出限制");
        return text;
    }

    private static void allowed(Map<String,Object> input, Set<String> keys) {
        if (!keys.containsAll(input.keySet())) throw invalid("请求含不支持的字段");
    }

    private static ApiException invalid(String message) {
        return new ApiException(400, "INVALID_INPUT", message);
    }
}
