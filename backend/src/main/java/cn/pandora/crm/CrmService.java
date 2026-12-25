package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import cn.pandora.common.Writes;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

import static cn.pandora.common.Db.n;
import static cn.pandora.common.Db.s;

/**
 * Customer profile, contacts, fixed store summary and the surrounding customer projections.
 * Authorization runs before any value is placed in a response; a list search, count or aggregate
 * never uses a field the caller cannot currently read.
 */
@Service
public class CrmService {
    private static final Set<String> PROFILE_KEYS = Set.copyOf(CrmPermissions.PROFILE_FIELDS);
    private static final Set<String> CONTACT_KEYS = Set.copyOf(CrmPermissions.CONTACT_FIELDS);

    private final Db db;
    private final CrmPermissions permissions;
    private final CrmTaskQueryService taskQuery;
    private final CrmFollowUpService followUps;
    private final CrmStoreSummary storeSummary;

    @Autowired
    public CrmService(Db db, CrmPermissions permissions, CrmCatalog ignoredCatalog,
                      CrmTaskQueryService taskQuery, CrmFollowUpService followUps,
                      CrmStoreSummary storeSummary) {
        this.db = db;
        this.permissions = permissions;
        this.taskQuery = taskQuery;
        this.followUps = followUps;
        this.storeSummary = storeSummary;
    }

    /** Compatibility constructor for focused tests of the surviving profile/contact surface. */
    public CrmService(Db db, CrmPermissions permissions, CrmCatalog ignoredCatalog,
                      CrmTaskQueryService taskQuery, CrmFollowUpService followUps,
                      java.time.Clock clock) {
        this(db, permissions, ignoredCatalog, taskQuery, followUps,
                new CrmStoreSummary(db, permissions, clock));
    }

    public Map<String,Object> summary(Actor actor) {
        permissions.requireEmployee(actor);
        return permissions.summary(actor);
    }

    public Map<String,Object> grants(Actor actor) {
        return permissions.grants(actor);
    }

    public Map<String,Object> grants(Actor actor, Map<String,String> filters) {
        return permissions.grants(actor, filters);
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> customers(Actor actor, Map<String,String> filters) {
        permissions.requireEmployee(actor);
        CrmPermissions.Scope scope = permissions.customerReadScope(actor);
        String query = trim(filters.get("q"), 200, "搜索内容");
        String kind = trim(filters.get("kind"), 12, "客户类型");
        if (kind != null && !Set.of("personal", "company").contains(kind)) throw invalid("客户类型无效");
        String active = trim(filters.get("active"), 12, "活跃筛选");
        if (active != null && !Set.of("true", "false", "active", "all", "1", "0")
                .contains(active.toLowerCase(Locale.ROOT))) throw invalid("活跃筛选无效");
        boolean activeOnly = active != null && Set.of("true", "active", "1")
                .contains(active.toLowerCase(Locale.ROOT));
        int limit = limit(filters.get("limit")), offset = offset(filters.get("offset"));
        if (!scope.all() && scope.customerIds().isEmpty()) return page(List.of(), 0, limit, offset);
        StringBuilder where = new StringBuilder(" WHERE c.organization_id=?");
        List<Object> args = new ArrayList<>(); args.add(actor.organizationId());
        if (!scope.all()) {
            where.append(" AND c.id IN (").append(placeholders(scope.customerIds().size())).append(")");
            args.addAll(scope.customerIds());
        }
        if (activeOnly) {
            where.append(" AND EXISTS (SELECT 1 FROM tasks t JOIN task_versions v "
                    + "ON v.organization_id=t.organization_id AND v.id=t.current_version_id "
                    + "WHERE t.organization_id=c.organization_id AND t.deleted_at IS NULL "
                    + "AND t.execution_state<>'done' AND v.status='applied' AND v.customer_id=c.id)");
        }
        List<Map<String,Object>> candidates = db.list("SELECT c.id,c.kind,c.name,c.phone,c.email,c.profile_source,"
                + "c.remarks,c.row_version,c.created_at FROM customers c" + where + " ORDER BY c.id", args.toArray());
        Map<String,List<Map<String,Object>>> contactsByCustomer = contactsFor(actor.organizationId(), candidateIds(candidates));
        List<Map<String,Object>> visible = new ArrayList<>();
        for (var row : candidates) {
            String id = s(row, "id");
            if (!permissions.nameReadable(actor, id)) continue;
            Set<String> profileRead = permissions.readableFields(actor, id, CrmPermissions.PROFILE, "");
            if (kind != null) {
                if (profileRead != null && !profileRead.contains("kind")) continue;
                if (!kind.equals(s(row, "kind"))) continue;
            }
            if (query != null && !matches(actor, id, row, contactsByCustomer.getOrDefault(id, List.of()),
                    profileRead, query)) continue;
            visible.add(listRow(row, profileRead));
        }
        visible.sort(Comparator
                .comparing((Map<String,Object> item) -> String.valueOf(item.getOrDefault("name", "")))
                .thenComparing(item -> String.valueOf(item.get("id"))));
        long total = visible.size();
        int from = Math.min(offset, visible.size());
        int to = Math.min(from + limit, visible.size());
        return page(new ArrayList<>(visible.subList(from, to)), total, limit, offset);
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> customer(Actor actor, String id) {
        permissions.requireEmployee(actor);
        permissions.requireVisibleCustomer(actor, id);
        var row = db.find("SELECT c.id,c.kind,c.name,c.phone,c.email,c.profile_source,c.remarks,"
                + "c.row_version,c.created_at FROM customers c WHERE c.organization_id=? AND c.id=?",
                actor.organizationId(), id);
        if (row == null) throw new ApiException(404, "CUSTOMER_NOT_FOUND", "客户不存在或无权查看");
        return projectCustomer(actor, row);
    }

    // ---- Profile writes.

    public Map<String,Object> createCustomer(Actor actor, Map<String,Object> input) {
        permissions.requireEmployee(actor);
        allowed(input, PROFILE_KEYS);
        permissions.requireCollection(actor, null, CrmPermissions.PROFILE, "", CrmPermissions.CREATE);
        for (String key : input.keySet()) {
            if (input.get(key) == null) continue;
            permissions.requireCompanyFieldCreate(actor, CrmPermissions.PROFILE, key);
        }
        String kind = required(input.get("kind"), "客户类型", 12);
        if (!Set.of("personal", "company").contains(kind)) throw invalid("客户类型无效");
        String name = required(input.get("name"), "客户名称", 200);
        String id = Db.id();
        db.update("INSERT INTO customers(id,organization_id,kind,name,phone,email,profile_source,remarks,created_by) "
                        + "VALUES(?,?,?,?,?,?,?,?,?)", id, actor.organizationId(), kind, name,
                contactValue("phone",input.get("phone")), contactValue("email",input.get("email")),
                optional(input.get("profileSource"), 200, "来源"), optional(input.get("remarks"), 4000, "备注"),
                actor.id());
        return writeResult(actor, id);
    }

    public Map<String,Object> updateCustomer(Actor actor, String id, String match, Map<String,Object> input) {
        permissions.requireEmployee(actor);
        allowed(input, PROFILE_KEYS);
        var current = db.find("SELECT * FROM customers WHERE organization_id=? AND id=?", actor.organizationId(), id);
        if (current == null) throw new ApiException(404, "CUSTOMER_NOT_FOUND", "客户不存在或无权查看");
        Writes.checkVersion(match, n(current, "rowVersion"));
        if (input.isEmpty()) throw invalid("请提供需要修改的内容");
        List<String> sets = new ArrayList<>(); List<Object> args = new ArrayList<>();
        for (String key : CrmPermissions.PROFILE_FIELDS) {
            if (!input.containsKey(key)) continue;
            String column = profileColumn(key);
            boolean contactField = key.equals("phone") || key.equals("email");
            String value = contactField ? optional(input.get(key),Integer.MAX_VALUE,key) : optional(input.get(key), "remarks".equals(key) ? 4000 : ("name".equals(key) ? 200 : ("phone".equals(key) ? 40 : 200)), "客户字段");
            if (key.equals("name") && (value == null || value.isEmpty())) throw invalid("请填写客户名称");
            if (key.equals("kind")
                    && (value == null || !Set.of("personal", "company").contains(value)))
                throw invalid("客户类型无效");
            String previous = s(current, column);
            if (Objects.equals(previous, value) || (contactField && value!=null && previous!=null && value.equals(previous.strip()))) continue;
            boolean first = previous == null || previous.isEmpty();
            permissions.requireFieldWrite(actor, id, CrmPermissions.PROFILE, "", key, first);
            if (contactField) value = contactValue(key,input.get(key));
            sets.add(column + "=?"); args.add(value);
        }
        if (sets.isEmpty()) throw invalid("请提供需要修改的内容");
        args.add(actor.organizationId()); args.add(id);
        db.update("UPDATE customers SET " + String.join(",", sets)
                + ",row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?", args.toArray());
        return writeResult(actor, id);
    }

    // ---- Contacts.

    public Map<String,Object> createContact(Actor actor, String customerId, Map<String,Object> input) {
        permissions.requireEmployee(actor);
        allowed(input, CONTACT_KEYS);
        permissions.requireCustomerExists(actor, customerId);
        requireCompany(actor, customerId);
        permissions.requireCollection(actor, customerId, CrmPermissions.CONTACT, "", CrmPermissions.CREATE);
        for (String key : input.keySet()) {
            if (input.get(key) != null) permissions.requireFieldWrite(actor, customerId, CrmPermissions.CONTACT, "", key, true);
        }
        String name = required(input.get("name"), "联系人姓名", 100);
        String id = Db.id();
        db.update("INSERT INTO customer_contacts(id,organization_id,customer_id,name,title,phone,email) VALUES(?,?,?,?,?,?,?)",
                id, actor.organizationId(), customerId, name, optional(input.get("title"), 100, "联系人职务"),
                contactValue("phone",input.get("phone")), contactValue("email",input.get("email")));
        return contactResult(actor, customerId, id);
    }

    public Map<String,Object> updateContact(Actor actor, String contactId, String match, Map<String,Object> input) {
        permissions.requireEmployee(actor);
        allowed(input, CONTACT_KEYS);
        var current = contactRow(actor.organizationId(), contactId);
        if (current == null || current.get("deletedAt") != null)
            throw new ApiException(404, "CONTACT_NOT_FOUND", "联系人不存在");
        String customerId = s(current, "customerId");
        requireCompany(actor, customerId);
        Writes.checkVersion(match, n(current, "rowVersion"));
        if (input.isEmpty()) throw invalid("请提供需要修改的内容");
        List<String> sets = new ArrayList<>(); List<Object> args = new ArrayList<>();
        for (String key : CrmPermissions.CONTACT_FIELDS) {
            if (!input.containsKey(key)) continue;
            int max = key.equals("name") ? 100 : (key.equals("title") ? 100 : (key.equals("phone") ? 40 : 200));
            boolean contactField = key.equals("phone") || key.equals("email");
            String value = contactField ? optional(input.get(key),Integer.MAX_VALUE,key) : optional(input.get(key), max, "联系人字段");
            if (key.equals("name") && (value == null || value.isEmpty())) throw invalid("请填写联系人姓名");
            String previous = s(current, key);
            if (Objects.equals(previous, value) || (contactField && value!=null && previous!=null && value.equals(previous.strip()))) continue;
            permissions.requireFieldWrite(actor, customerId, CrmPermissions.CONTACT, "", key,
                    previous == null || previous.isEmpty());
            if (contactField) value = contactValue(key,input.get(key));
            sets.add(key + "=?"); args.add(value);
        }
        if (sets.isEmpty()) throw invalid("请提供需要修改的内容");
        args.add(actor.organizationId()); args.add(contactId);
        db.update("UPDATE customer_contacts SET " + String.join(",", sets)
                + ",row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?", args.toArray());
        return contactResult(actor, customerId, contactId);
    }

    public Map<String,Object> deleteContact(Actor actor, String contactId) {
        permissions.requireEmployee(actor);
        var current = contactRow(actor.organizationId(), contactId);
        if (current == null || current.get("deletedAt") != null)
            throw new ApiException(404, "CONTACT_NOT_FOUND", "联系人不存在");
        String customerId = s(current, "customerId");
        permissions.requireCollection(actor, customerId, CrmPermissions.CONTACT, "", CrmPermissions.DELETE);
        db.update("UPDATE customer_contacts SET deleted_at=UTC_TIMESTAMP(6),deleted_by=?,"
                + "row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                actor.id(), actor.organizationId(), contactId);
        recordAudit(actor, "contact", contactId, customerId, current);
        return Map.of("id", contactId, "customerId", customerId, "deleted", true);
    }

    // ---- Replay fences: run before a cached write response may be returned.

    public void requireCreateCustomerAuthority(Actor actor) {
        permissions.requireEmployee(actor);
        permissions.requireCollection(actor, null, CrmPermissions.PROFILE, "", CrmPermissions.CREATE);
    }

    public void requireAnyCustomerAuthority(Actor actor, String customerId) {
        if (!permissions.founder(actor))
            throw new ApiException(403, "FORBIDDEN", "当前账号无权维护该客户资料");
        permissions.requireCustomerExists(actor, customerId);
    }

    public void requireContactAuthority(Actor actor, String contactId) {
        var row = contactRow(actor.organizationId(), contactId);
        if (row == null || row.get("deletedAt") != null)
            throw new ApiException(404, "CONTACT_NOT_FOUND", "联系人不存在");
        requireAnyCustomerAuthority(actor, s(row, "customerId"));
    }

    // ---- Projection helpers.

    private Map<String,Object> projectCustomer(Actor actor, Map<String,Object> row) {
        String customerId = s(row, "id");
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("id", customerId);
        result.put("rowVersion", n(row, "rowVersion"));
        Set<String> profile = permissions.readableFields(actor, customerId, CrmPermissions.PROFILE, "");
        boolean profileReadable = profile == null || !profile.isEmpty();
        result.put("profileReadable", profileReadable);
        for (String key : CrmPermissions.PROFILE_READ_FIELDS) {
            if (readable(profile, key)) result.put(key, row.get(key));
        }
        result.put("readableProfileFields", profile == null ? CrmPermissions.PROFILE_READ_FIELDS : new ArrayList<>(profile));
        result.put("contacts", projectContacts(actor, customerId));
        result.put("storeSummary", storeSummary.project(actor, customerId));
        result.put("storeReadableFields", storeSummary.readableFields(actor, customerId));
        Map<String,Object> taskView = taskQuery.customerTaskView(actor, customerId, 1);
        result.put("taskReadable", taskView.get("readable"));
        if (Boolean.TRUE.equals(taskView.get("readable"))) {
            result.put("tasks", taskView.get("items"));
            Map<String,Object> summary = new LinkedHashMap<>();
            summary.put("open", taskView.get("open"));
            summary.put("done", taskView.get("done"));
            summary.put("overdue", taskView.get("overdue"));
            result.put("taskSummary", summary);
        }
        Map<String,Object> followUpView = followUps.preview(actor, customerId, 5);
        result.put("followUpReadable", followUpView.get("readable"));
        if (Boolean.TRUE.equals(followUpView.get("readable"))) result.put("followUps", followUpView.get("items"));
        return result;
    }

    private List<Map<String,Object>> projectContacts(Actor actor, String customerId) {
        Set<String> read = permissions.readableFields(actor, customerId, CrmPermissions.CONTACT, "");
        if (read != null && read.isEmpty()) return List.of();
        List<Map<String,Object>> result = new ArrayList<>();
        for (var row : db.list("SELECT * FROM customer_contacts WHERE organization_id=? AND customer_id=? "
                + "AND deleted_at IS NULL ORDER BY created_at,id", actor.organizationId(), customerId)) {
            Map<String,Object> item = new LinkedHashMap<>();
            item.put("id", s(row, "id"));
            item.put("rowVersion", n(row, "rowVersion"));
            boolean hasField = false;
            for (String key : CrmPermissions.CONTACT_FIELDS)
                if (readable(read, key)) {
                    item.put(key, row.get(key));
                    hasField = true;
                }
            if (hasField) result.add(item);
        }
        return result;
    }

    private static boolean readable(Set<String> read, String key) {
        return read == null || read.contains(key);
    }

    private static String profileColumn(String key) {
        return switch (key) {
            case "profileSource" -> "profile_source";
            case "createdAt" -> "created_at";
            default -> key;
        };
    }

    private Map<String,Object> listRow(Map<String,Object> row, Set<String> profile) {
        Map<String,Object> item = new LinkedHashMap<>();
        item.put("id", s(row, "id"));
        item.put("rowVersion", n(row, "rowVersion"));
        for (String key : CrmPermissions.PROFILE_READ_FIELDS) {
            if (!readable(profile, key)) continue;
            item.put(key, row.get(key));
        }
        item.put("profileReadable", profile == null || !profile.isEmpty());
        return item;
    }

    private boolean matches(Actor actor, String customerId, Map<String,Object> row,
                            List<Map<String,Object>> contacts, Set<String> profile, String query) {
        String needle = query.toLowerCase(Locale.ROOT);
        for (String key : List.of("name", "phone", "email")) {
            if (!readable(profile, key)) continue;
            if (contains(row.get(key), needle)) return true;
        }
        if (contacts.isEmpty()) return false;
        Set<String> contactRead = permissions.readableFields(actor, customerId, CrmPermissions.CONTACT, "");
        if (contactRead != null && contactRead.isEmpty()) return false;
        for (var contact : contacts) {
            for (String key : CrmPermissions.CONTACT_FIELDS) {
                if (!readable(contactRead, key)) continue;
                if (contains(contact.get(key), needle)) return true;
            }
        }
        return false;
    }

    private static boolean contains(Object value, String needle) {
        return value != null && value.toString().toLowerCase(Locale.ROOT).contains(needle);
    }

    private Map<String,Object> writeResult(Actor actor, String customerId) {
        var row = db.find("SELECT row_version FROM customers WHERE organization_id=? AND id=?",
                actor.organizationId(), customerId);
        return Map.of("id", customerId, "rowVersion", n(row, "rowVersion"), "updated", true);
    }

    private Map<String,Object> contactResult(Actor actor, String customerId, String contactId) {
        var row = contactRow(actor.organizationId(), contactId);
        return Map.of("id", contactId, "customerId", customerId, "rowVersion", n(row, "rowVersion"), "updated", true);
    }

    private Map<String,Object> contactRow(String organizationId, String contactId) {
        return db.find("SELECT * FROM customer_contacts WHERE organization_id=? AND id=?", organizationId, contactId);
    }

    private void requireCompany(Actor actor, String customerId) {
        var row = db.find("SELECT kind FROM customers WHERE organization_id=? AND id=?", actor.organizationId(), customerId);
        if (row == null) throw new ApiException(404, "CUSTOMER_NOT_FOUND", "客户不存在或无权查看");
        if (!"company".equals(s(row, "kind"))) throw invalid("只有企业客户可以维护联系人");
    }

    private void recordAudit(Actor actor, String objectType, String objectId, String customerId,
                             Map<String,Object> snapshot) {
        db.update("INSERT INTO crm_record_audit(id,organization_id,object_type,object_id,customer_id,action,"
                        + "snapshot_json,actor_id) VALUES(?,?,?,?,?,'delete',?,?)", Db.id(), actor.organizationId(),
                objectType, objectId, customerId, db.json(snapshot), actor.id());
    }

    private Map<String,List<Map<String,Object>>> contactsFor(String organizationId, List<String> customerIds) {
        Map<String,List<Map<String,Object>>> result = new LinkedHashMap<>();
        if (customerIds.isEmpty()) return result;
        List<Object> args = new ArrayList<>(); args.add(organizationId);
        args.addAll(customerIds);
        for (var row : db.list("SELECT * FROM customer_contacts WHERE organization_id=? AND deleted_at IS NULL "
                + "AND customer_id IN (" + placeholders(customerIds.size()) + ") ORDER BY created_at,id", args.toArray())) {
            result.computeIfAbsent(s(row, "customerId"), key -> new ArrayList<>()).add(row);
        }
        return result;
    }

    private static List<String> candidateIds(List<Map<String,Object>> rows) {
        return rows.stream().map(row -> s(row, "id")).toList();
    }

    private static Map<String,Object> page(List<Map<String,Object>> items, long total, int limit, int offset) {
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("items", items);
        result.put("total", total);
        result.put("limit", limit);
        result.put("offset", offset);
        result.put("nextOffset", offset + items.size() < total ? offset + items.size() : null);
        return result;
    }

    private static String placeholders(int count) {
        return String.join(",", Collections.nCopies(count, "?"));
    }

    private static int limit(String raw) {
        if (raw == null || raw.isBlank()) return 50;
        try {
            int value = Integer.parseInt(raw.strip());
            return Math.max(1, Math.min(200, value));
        } catch (NumberFormatException error) {
            throw invalid("分页大小无效");
        }
    }

    private static int offset(String raw) {
        if (raw == null || raw.isBlank()) return 0;
        try {
            return Math.max(0, Integer.parseInt(raw.strip()));
        } catch (NumberFormatException error) {
            throw invalid("分页位置无效");
        }
    }

    private static String trim(String value, int max, String label) {
        if (value == null) return null;
        String text = value.strip();
        if (text.isEmpty()) return null;
        if (text.length() > max) throw invalid(label + "最多" + max + "字");
        return text;
    }

    private static String required(Object value, String label, int max) {
        String text = value == null ? null : value.toString().strip();
        if (text == null || text.isEmpty()) throw invalid("请填写" + label);
        if (text.length() > max) throw invalid(label + "最多" + max + "字");
        return text;
    }

    private static String contactValue(String key, Object raw) {
        String value = raw == null ? "" : raw.toString().strip();
        if (value.isEmpty()) return null;
        if ("phone".equals(key)) {
            String digits = value.replace(" ", "").replace("-", "");
            if (value.length()>40 || !value.matches("[+]?[0-9]+([ -][0-9]+)*")
                    || !digits.matches("1[3-9][0-9]{9}|0[0-9]{9,11}|[+][1-9][0-9]{7,14}"))
                throw new ApiException(400,"INVALID_PHONE","请输入正确的电话号码");
        } else {
            String atom = "[a-zA-Z0-9!#$%&'*+/=?^_`{|}~-]+";
            String label = "[a-zA-Z0-9](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?";
            if (value.length()>200 || !value.matches(atom+"([.]"+atom+")*@"+label+"([.]"+label+")+"))
                throw new ApiException(400,"INVALID_EMAIL","请输入正确的邮箱地址");
        }
        return value;
    }

    private static String optional(Object value, int max, String label) {
        if (value == null) return null;
        String text = value.toString().strip();
        if (text.isEmpty()) return null;
        if (text.length() > max) throw invalid(label + "最多" + max + "字");
        return text;
    }

    private static void allowed(Map<String,Object> input, Set<String> keys) {
        if (!keys.containsAll(input.keySet())) throw invalid("请求含不支持的字段");
    }

    private static ApiException invalid(String message) {
        return new ApiException(400, "INVALID_INPUT", message);
    }
}
