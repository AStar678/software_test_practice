package cn.pandora.business;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import cn.pandora.common.Writes;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;

import java.sql.Date;
import java.time.Clock;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.*;

import static cn.pandora.common.Db.n;
import static cn.pandora.common.Db.s;

@Service
public class BusinessService {
    public static final Set<String> BUSINESS_TYPES = Set.of("order","annual_pass","service","visit","salon","other");
    private final Db db;
    private final BusinessPermissions permissions;
    private final Clock clock;

    public BusinessService(Db db, BusinessPermissions permissions, Clock clock) {
        this.db = db;
        this.permissions = permissions;
        this.clock = clock;
    }

    public Map<String,Object> summary(Actor actor) { return permissions.serialize(permissions.summary(actor)); }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> customers(Actor actor, Map<String,String> filters) {
        BusinessPermissions.Scope scope = permissions.businessVisibilityScope(actor);
        BusinessPermissions.Scope profile = permissions.customerReadScope(actor);
        String query = trim(filters.get("q"), 200, "搜索内容");
        String kind = trim(filters.get("kind"), 12, "客户类型");
        if (kind != null && !Set.of("personal","company").contains(kind)) throw invalid("客户类型无效");
        int limit = limit(filters.get("limit")), offset = offset(filters.get("offset"));
        StringBuilder where = new StringBuilder(" WHERE c.organization_id=?");
        List<Object> args = new ArrayList<>(); args.add(actor.organizationId());
        if (query != null) {
            String needle = "%" + query.toLowerCase(Locale.ROOT) + "%";
            where.append(" AND (LOWER(c.name) LIKE ? OR LOWER(COALESCE(c.phone,'')) LIKE ? OR LOWER(COALESCE(c.email,'')) LIKE ?)");
            args.add(needle); args.add(needle); args.add(needle);
        }
        if (kind != null) { where.append(" AND c.kind=?"); args.add(kind); }
        if (!scope.all()) {
            if (scope.customerIds().isEmpty()) return Map.of("items", List.of(), "total", 0);
            where.append(" AND c.id IN (").append(placeholders(scope.customerIds().size())).append(")");
            args.addAll(scope.customerIds());
        }
        long total = n(db.one("SELECT COUNT(*) AS c FROM customers c" + where, args.toArray()), "c");
        var pageArgs = new ArrayList<>(args); pageArgs.add(limit); pageArgs.add(offset);
        List<Map<String,Object>> items = new ArrayList<>();
        for (var row : db.list("SELECT c.id,c.kind,c.name,c.phone,c.email,c.service_need,c.row_version,c.updated_at"
                + " FROM customers c" + where + " ORDER BY c.name,c.id LIMIT ? OFFSET ?", pageArgs.toArray())) {
            Map<String,Object> item = new LinkedHashMap<>(row);
            boolean profileRead = profile.covers(s(row, "id"));
            item.put("profileReadable", profileRead);
            if (!profileRead) {
                item.put("phone", null);
                item.put("email", null);
                item.put("serviceNeed", null);
            }
            items.add(item);
        }
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("items", items); result.put("total", total); result.put("limit", limit); result.put("offset", offset);
        result.put("nextOffset", offset + items.size() < total ? offset + items.size() : null);
        return result;
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> customer(Actor actor, String id) {
        BusinessPermissions.Scope read = permissions.customerReadScope(actor);
        BusinessPermissions.Scope business = permissions.businessVisibilityScope(actor);
        // Statistics authority never grants customer detail: only the normal customer or business
        // visibility scope may read a customer, including direct requests outside a list result.
        if (!business.covers(id)) throw new ApiException(404, "CUSTOMER_NOT_FOUND", "客户不存在或无权查看");
        var customer = db.find("SELECT c.id,c.kind,c.name,c.phone,c.email,c.service_need,c.row_version,c.created_at,c.updated_at "
                + "FROM customers c WHERE c.organization_id=? AND c.id=?", actor.organizationId(), id);
        if (customer == null) throw new ApiException(404, "CUSTOMER_NOT_FOUND", "客户不存在或无权查看");
        Map<String,Object> result = new LinkedHashMap<>(customer);
        boolean profileRead = read.covers(id);
        if (!profileRead) {
            result.remove("phone"); result.remove("email"); result.remove("serviceNeed");
        }
        result.put("profileReadable", profileRead);
        result.put("contacts", profileRead ? contacts(actor.organizationId(), id) : List.of());
        result.put("memberships", profileRead ? memberships(actor.organizationId(), id, today(actor)) : List.of());
        result.put("businessRecords", businessRecordHistory(actor, business, id));
        return result;
    }

    public void requireCustomerCreate(Actor actor) {
        permissions.requireCustomerCreate(actor);
    }

    public void requireCustomerWrite(Actor actor, String customerId) {
        permissions.requireCustomerWrite(actor, customerId);
    }

    public void requireMembershipWrite(Actor actor, String membershipId) {
        var row = db.find("SELECT customer_id FROM customer_memberships WHERE organization_id=? AND id=?",
                actor.organizationId(), membershipId);
        if (row == null) throw new ApiException(404, "NOT_FOUND", "会员资格不存在");
        permissions.requireCustomerWrite(actor, s(row, "customerId"));
    }

    public void requireBusinessCreate(Actor actor, Map<String,Object> input) {
        permissions.requireBusinessWrite(actor, customerIds(input.get("customerIds")));
    }

    public Map<String,Object> createCustomer(Actor actor, Map<String,Object> input) {
        allowed(input, Set.of("kind","name","phone","email","serviceNeed"));
        permissions.requireCustomerCreate(actor);
        String kind = requiredText(input.get("kind"), "客户类型", 12);
        if (!Set.of("personal","company").contains(kind)) throw invalid("客户类型无效");
        String name = requiredText(input.get("name"), "客户名称", 200);
        String id = Db.id();
        db.update("INSERT INTO customers(id,organization_id,kind,name,phone,email,service_need,created_by) VALUES(?,?,?,?,?,?,?,?)",
                id, actor.organizationId(), kind, name, optionalText(input.get("phone"),"联系电话",40),
                optionalText(input.get("email"),"联系邮箱",200), optionalText(input.get("serviceNeed"),"服务需求",4000), actor.id());
        return customer(actor, id);
    }

    public Map<String,Object> updateCustomer(Actor actor, String id, String match, Map<String,Object> input) {
        allowed(input, Set.of("name","phone","email","serviceNeed"));
        permissions.requireCustomerWrite(actor, id);
        var current = db.one("SELECT row_version FROM customers WHERE organization_id=? AND id=?", actor.organizationId(), id);
        Writes.checkVersion(match, n(current, "rowVersion"));
        if (input.isEmpty()) throw invalid("请提供需要修改的内容");
        List<String> sets = new ArrayList<>(); List<Object> args = new ArrayList<>();
        putText(sets, args, "name", input.get("name"), true, 200, "客户名称");
        putText(sets, args, "phone", input.get("phone"), false, 40, "联系电话");
        putText(sets, args, "email", input.get("email"), false, 200, "联系邮箱");
        putText(sets, args, "service_need", input.get("serviceNeed"), false, 4000, "服务需求");
        if (sets.isEmpty()) throw invalid("请提供需要修改的内容");
        args.add(actor.organizationId()); args.add(id);
        db.update("UPDATE customers SET " + String.join(",", sets) + ",row_version=row_version+1,updated_at=UTC_TIMESTAMP(6)"
                + " WHERE organization_id=? AND id=?", args.toArray());
        return customer(actor, id);
    }

    public Map<String,Object> createContact(Actor actor, String customerId, Map<String,Object> input) {
        allowed(input, Set.of("name","title","phone","email"));
        permissions.requireCustomerWrite(actor, customerId);
        requireCompany(customerId, actor.organizationId());
        String id = Db.id();
        db.update("INSERT INTO customer_contacts(id,organization_id,customer_id,name,title,phone,email) VALUES(?,?,?,?,?,?,?)",
                id, actor.organizationId(), customerId, requiredText(input.get("name"), "联系人姓名", 100),
                optionalText(input.get("title"),"联系人职务",100), optionalText(input.get("phone"),"联系人电话",40),
                optionalText(input.get("email"),"联系人邮箱",200));
        return Map.of("id", id, "customerId", customerId, "rowVersion", 1);
    }

    public Map<String,Object> updateContact(Actor actor, String customerId, String contactId, String match, Map<String,Object> input) {
        allowed(input, Set.of("name","title","phone","email"));
        permissions.requireCustomerWrite(actor, customerId);
        requireCompany(customerId, actor.organizationId());
        var current = db.find("SELECT row_version FROM customer_contacts WHERE organization_id=? AND customer_id=? AND id=?",
                actor.organizationId(), customerId, contactId);
        if (current == null) throw new ApiException(404, "NOT_FOUND", "联系人不存在");
        Writes.checkVersion(match, n(current, "rowVersion"));
        List<String> sets = new ArrayList<>(); List<Object> args = new ArrayList<>();
        putText(sets, args, "name", input.get("name"), true, 100, "联系人姓名");
        putText(sets, args, "title", input.get("title"), false, 100, "联系人职务");
        putText(sets, args, "phone", input.get("phone"), false, 40, "联系人电话");
        putText(sets, args, "email", input.get("email"), false, 200, "联系人邮箱");
        if (sets.isEmpty()) throw invalid("请提供需要修改的内容");
        args.add(actor.organizationId()); args.add(customerId); args.add(contactId);
        db.update("UPDATE customer_contacts SET " + String.join(",", sets) + ",row_version=row_version+1,updated_at=UTC_TIMESTAMP(6)"
                + " WHERE organization_id=? AND customer_id=? AND id=?", args.toArray());
        return Map.of("id", contactId, "customerId", customerId, "updated", true);
    }

    public Map<String,Object> deleteContact(Actor actor, String customerId, String contactId) {
        permissions.requireCustomerWrite(actor, customerId);
        int changed = db.update("DELETE FROM customer_contacts WHERE organization_id=? AND customer_id=? AND id=?",
                actor.organizationId(), customerId, contactId);
        if (changed != 1) throw new ApiException(404, "NOT_FOUND", "联系人不存在");
        return Map.of("id", contactId, "deleted", true);
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> businessRecords(Actor actor, Map<String,String> filters) {
        permissions.requireBusinessView(actor);
        BusinessPermissions.Scope scope = permissions.businessVisibilityScope(actor);
        String type = trim(filters.get("type"), 32, "业务类型");
        String status = trim(filters.get("status"), 12, "业务状态");
        if (type != null && !BUSINESS_TYPES.contains(type)) throw invalid("业务类型无效");
        if (status != null && !Set.of("pending","happened","cancelled").contains(status)) throw invalid("业务状态无效");
        LocalDate from = date(filters.get("from"), "开始日期"), to = date(filters.get("to"), "结束日期");
        if (from != null && to != null && from.isAfter(to)) throw invalid("开始日期不能晚于结束日期");
        int limit = limit(filters.get("limit")), offset = offset(filters.get("offset"));
        StringBuilder where = new StringBuilder(" WHERE b.organization_id=?");
        List<Object> args = new ArrayList<>(); args.add(actor.organizationId());
        if (type != null) { where.append(" AND b.business_type=?"); args.add(type); }
        if (status != null) { where.append(" AND b.status=?"); args.add(status); }
        if (from != null) { where.append(" AND b.business_date>=?"); args.add(Date.valueOf(from)); }
        if (to != null) { where.append(" AND b.business_date<=?"); args.add(Date.valueOf(to)); }
        appendVisibility(where, args, actor.organizationId(), scope, "b");
        long total = n(db.one("SELECT COUNT(*) AS c FROM business_records b" + where, args.toArray()), "c");
        var pageArgs = new ArrayList<>(args); pageArgs.add(limit); pageArgs.add(offset);
        List<Map<String,Object>> rows = db.list("SELECT b.id,b.title,b.business_type,b.business_date,b.status,b.owner_employee_id,"
                + "b.row_version,b.created_at,b.updated_at,o.display_name AS owner_name FROM business_records b "
                + "JOIN users o ON o.organization_id=b.organization_id AND o.id=b.owner_employee_id" + where
                + " ORDER BY b.business_date DESC,b.id LIMIT ? OFFSET ?", pageArgs.toArray());
        List<Map<String,Object>> items = new ArrayList<>();
        for (var row : rows) items.add(decorateBusiness(actor.organizationId(), row));
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("items", items); result.put("total", total); result.put("limit", limit); result.put("offset", offset);
        result.put("nextOffset", offset + items.size() < total ? offset + items.size() : null);
        return result;
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> businessRecord(Actor actor, String id) {
        // Resolve the caller's authority before looking the record up: a caller with neither a
        // business visibility grant nor statistics authority must get the same refusal whether or
        // not the same-company record exists.
        boolean businessReader = permissions.canReadBusiness(actor);
        if (!businessReader) permissions.requireStats(actor);
        var row = db.find("SELECT b.id,b.title,b.business_type,b.business_date,b.status,b.owner_employee_id,"
                + "b.row_version,b.created_at,b.updated_at,o.display_name AS owner_name FROM business_records b "
                + "JOIN users o ON o.organization_id=b.organization_id AND o.id=b.owner_employee_id "
                + "WHERE b.organization_id=? AND b.id=?", actor.organizationId(), id);
        if (row == null) throw new ApiException(404, "NOT_FOUND", "业务记录不存在");
        List<String> customerIds = customerIds(actor.organizationId(), id);
        if (businessReader && !customerIds.isEmpty() && permissions.businessVisibilityScope(actor).coversAll(customerIds)) {
            Map<String,Object> full = decorateBusiness(actor.organizationId(), row);
            full.put("view", "full");
            return full;
        }
        // A statistics reader without coverage of every linked customer only receives a separately
        // constructed, field-limited projection of an occurred business that has contribution facts.
        permissions.requireStats(actor);
        boolean summaryReadable = "happened".equals(s(row, "status"))
                && db.find("SELECT 1 AS ok FROM business_contributions WHERE organization_id=? AND business_id=? LIMIT 1",
                        actor.organizationId(), id) != null;
        if (!summaryReadable) throw new ApiException(404, "NOT_FOUND", "业务记录不存在");
        return businessSummary(row);
    }

    /** Only the statistics facts: no title, customer, contact, order data or staff roster. */
    private Map<String,Object> businessSummary(Map<String,Object> row) {
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("id", s(row, "id"));
        result.put("view", "summary");
        result.put("businessType", s(row, "businessType"));
        result.put("businessDate", s(row, "businessDate"));
        result.put("summary", typeLabel(s(row, "businessType")) + " · " + s(row, "businessDate"));
        return result;
    }

    public void requireBusinessUpdate(Actor actor, String id, Map<String,Object> input) {
        var current = db.find("SELECT status FROM business_records WHERE organization_id=? AND id=?", actor.organizationId(), id);
        if (current == null) throw new ApiException(404, "NOT_FOUND", "业务记录不存在");
        if (!"pending".equals(s(current, "status"))) throw new ApiException(409, "BUSINESS_RECORD_FROZEN", "已发生或已取消的业务记录不能修改");
        List<String> oldIds = customerIds(actor.organizationId(), id);
        List<String> newIds = input.containsKey("customerIds") ? customerIds(input.get("customerIds")) : oldIds;
        permissions.requireBusinessWrite(actor, oldIds);
        permissions.requireBusinessWrite(actor, newIds);
    }

    public Map<String,Object> createBusinessRecord(Actor actor, Map<String,Object> input) {
        allowed(input, Set.of("title","businessType","businessDate","status","customerIds","ownerEmployeeId","participantIds"));
        List<String> customerIds = customerIds(input.get("customerIds"));
        permissions.requireBusinessWrite(actor, customerIds);
        requireCustomers(actor.organizationId(), customerIds);
        String title = requiredText(input.get("title"), "业务名称", 200);
        String type = requiredText(input.get("businessType"), "业务类型", 32);
        if (!BUSINESS_TYPES.contains(type)) throw invalid("业务类型无效");
        LocalDate date = dateValue(input.get("businessDate"), "业务发生日期");
        String status = input.get("status") == null ? "pending" : requiredText(input.get("status"), "业务状态", 12);
        if (!Set.of("pending","happened","cancelled").contains(status)) throw invalid("业务状态无效");
        String owner = requiredText(input.get("ownerEmployeeId"), "主责员工", 36);
        List<String> participants = employeeIds(input.get("participantIds"));
        validateRoster(actor, owner, participants, true);
        if ("happened".equals(status) && date.isAfter(today(actor))) throw invalid("已发生业务的日期不能晚于公司今天");
        String id = Db.id();
        db.update("INSERT INTO business_records(id,organization_id,title,business_type,business_date,status,owner_employee_id,created_by) "
                        + "VALUES(?,?,?,?,?,?,?,?)",
                id, actor.organizationId(), title, type, Date.valueOf(date), status, owner, actor.id());
        replaceCustomers(actor.organizationId(), id, customerIds);
        replaceParticipants(actor.organizationId(), id, participants);
        if ("happened".equals(status)) freezeContributions(actor.organizationId(), id, owner, participants, date, type);
        return businessRecord(actor, id);
    }

    public Map<String,Object> updateBusinessRecord(Actor actor, String id, String match, Map<String,Object> input) {
        allowed(input, Set.of("title","businessType","businessDate","status","customerIds","ownerEmployeeId","participantIds"));
        requireBusinessUpdate(actor, id, input);
        var current = db.one("SELECT * FROM business_records WHERE organization_id=? AND id=?", actor.organizationId(), id);
        Writes.checkVersion(match, n(current, "rowVersion"));
        List<String> oldCustomerIds = customerIds(actor.organizationId(), id);
        List<String> newCustomerIds = input.containsKey("customerIds") ? customerIds(input.get("customerIds")) : oldCustomerIds;
        requireCustomers(actor.organizationId(), newCustomerIds);
        String title = input.containsKey("title") ? requiredText(input.get("title"), "业务名称", 200) : s(current, "title");
        String type = input.containsKey("businessType") ? requiredText(input.get("businessType"), "业务类型", 32) : s(current, "businessType");
        if (!BUSINESS_TYPES.contains(type)) throw invalid("业务类型无效");
        LocalDate date = input.containsKey("businessDate") ? dateValue(input.get("businessDate"), "业务发生日期") : LocalDate.parse(s(current, "businessDate"));
        String status = input.containsKey("status") ? requiredText(input.get("status"), "业务状态", 12) : s(current, "status");
        if (!Set.of("pending","happened","cancelled").contains(status)) throw invalid("业务状态无效");
        String owner = input.containsKey("ownerEmployeeId") ? requiredText(input.get("ownerEmployeeId"), "主责员工", 36) : s(current, "ownerEmployeeId");
        List<String> oldParticipants = participantIds(actor.organizationId(), id);
        List<String> participants = input.containsKey("participantIds") ? employeeIds(input.get("participantIds")) : oldParticipants;
        boolean rosterChanged = input.containsKey("ownerEmployeeId") && !owner.equals(s(current, "ownerEmployeeId"))
                || input.containsKey("participantIds") && !new HashSet<>(participants).equals(new HashSet<>(oldParticipants));
        validateRoster(actor, owner, participants, rosterChanged || "happened".equals(status));
        if ("happened".equals(status) && date.isAfter(today(actor))) throw invalid("已发生业务的日期不能晚于公司今天");
        db.update("UPDATE business_records SET title=?,business_type=?,business_date=?,status=?,owner_employee_id=?,"
                        + "row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                title, type, Date.valueOf(date), status, owner, actor.organizationId(), id);
        if (input.containsKey("customerIds")) replaceCustomers(actor.organizationId(), id, newCustomerIds);
        if (input.containsKey("participantIds")) replaceParticipants(actor.organizationId(), id, participants);
        if ("happened".equals(status)) freezeContributions(actor.organizationId(), id, owner, participants, date, type);
        return businessRecord(actor, id);
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> candidates(Actor actor, Map<String,String> filters) {
        if (!permissions.canReadBusiness(actor)) permissions.requireStats(actor);
        String query = trim(filters.get("q"), 100, "搜索内容");
        boolean includeInactive = "true".equals(filters.get("includeInactive"));
        if (includeInactive) permissions.requireStats(actor);
        List<Object> args = new ArrayList<>(); args.add(actor.organizationId());
        String where = includeInactive ? "" : " AND u.active=1 AND pr.active=1 AND ep.employee_id IS NOT NULL";
        if (query != null) {
            where += " AND (LOWER(u.display_name) LIKE ? OR LOWER(COALESCE(d.name,'')) LIKE ? OR LOWER(COALESCE(t.name,'')) LIKE ?)";
            String needle = "%" + query.toLowerCase(Locale.ROOT) + "%";
            args.add(needle); args.add(needle); args.add(needle);
        }
        var items = db.list("SELECT u.id,u.display_name,d.name AS department_name,t.name AS team_name,p.name AS position_name "
                + "FROM users u JOIN principals pr ON pr.organization_id=u.organization_id AND pr.id=u.id AND pr.account_type='employee' "
                + "LEFT JOIN employee_placements ep ON ep.organization_id=u.organization_id AND ep.employee_id=u.id "
                + "LEFT JOIN departments d ON d.organization_id=ep.organization_id AND d.id=ep.department_id "
                + "LEFT JOIN teams t ON t.organization_id=ep.organization_id AND t.id=ep.team_id "
                + "LEFT JOIN positions p ON p.organization_id=ep.organization_id AND p.id=ep.position_id "
                + "WHERE u.organization_id=?" + where + " ORDER BY u.display_name,u.id", args.toArray());
        return Map.of("items", items);
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> employeeStats(Actor actor, Map<String,String> filters) {
        permissions.requireStats(actor);
        String employeeId = requiredText(filters.get("employeeId"), "员工", 36);
        LocalDate from = date(filters.get("from"), "开始日期"), to = date(filters.get("to"), "结束日期");
        if (from == null || to == null) throw invalid("请选择完整的业务日期范围");
        if (from.isAfter(to)) throw invalid("开始日期不能晚于结束日期");
        var employee = db.find("SELECT u.id,u.display_name FROM users u JOIN principals p ON p.organization_id=u.organization_id "
                + "AND p.id=u.id AND p.account_type='employee' WHERE u.organization_id=? AND u.id=?",
                actor.organizationId(), employeeId);
        if (employee == null) throw new ApiException(404, "EMPLOYEE_NOT_FOUND", "员工不存在");
        int limit = limit(filters.get("limit")), offset = offset(filters.get("offset"));
        Object[] args = {actor.organizationId(), employeeId, Date.valueOf(from), Date.valueOf(to)};
        long total = n(db.one("SELECT COUNT(*) AS c FROM business_contributions WHERE organization_id=? AND employee_id=? "
                + "AND business_date BETWEEN ? AND ?", args), "c");
        long ownerCount = n(db.one("SELECT COUNT(*) AS c FROM business_contributions WHERE organization_id=? AND employee_id=? "
                + "AND business_date BETWEEN ? AND ? AND contribution_role='owner'", args), "c");
        long participantCount = n(db.one("SELECT COUNT(*) AS c FROM business_contributions WHERE organization_id=? AND employee_id=? "
                + "AND business_date BETWEEN ? AND ? AND contribution_role='participant'", args), "c");
        var items = db.list("SELECT business_id,business_type,business_date,contribution_role FROM business_contributions "
                        + "WHERE organization_id=? AND employee_id=? AND business_date BETWEEN ? AND ? "
                        + "ORDER BY business_date DESC,business_id LIMIT ? OFFSET ?",
                actor.organizationId(), employeeId, Date.valueOf(from), Date.valueOf(to), limit, offset).stream()
                .map(row -> {
                    Map<String,Object> item = new LinkedHashMap<>(row);
                    item.put("summary", typeLabel(s(row, "businessType")) + " · " + s(row, "businessDate"));
                    return item;
                }).toList();
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("employee", employee);
        result.put("from", from.toString());
        result.put("to", to.toString());
        result.put("total", total);
        result.put("ownerCount", ownerCount);
        result.put("participantCount", participantCount);
        result.put("items", items);
        result.put("limit", limit);
        result.put("offset", offset);
        result.put("nextOffset", offset + items.size() < total ? offset + items.size() : null);
        return result;
    }

    public Map<String,Object> createMembership(Actor actor, String customerId, Map<String,Object> input) {
        allowed(input, Set.of("membershipType","startDate","endDate","benefits"));
        permissions.requireCustomerWrite(actor, customerId);
        String type = requiredText(input.get("membershipType"), "会员类型", 100);
        LocalDate start = dateValue(input.get("startDate"), "开始日期");
        LocalDate end = dateValue(input.get("endDate"), "到期日期");
        if (end.isBefore(start)) throw invalid("到期日期不能早于开始日期");
        String id = Db.id();
        db.update("INSERT INTO customer_memberships(id,organization_id,customer_id,membership_type,start_date,end_date,created_by) VALUES(?,?,?,?,?,?,?)",
                id, actor.organizationId(), customerId, type, Date.valueOf(start), Date.valueOf(end), actor.id());
        if (input.get("benefits") != null) {
            for (Object value : list(input.get("benefits"))) {
                if (!(value instanceof Map<?,?> raw)) throw invalid("权益内容格式不正确");
                Map<String,Object> benefit = new LinkedHashMap<>();
                raw.forEach((key, item) -> benefit.put(String.valueOf(key), item));
                createBenefit(actor, id, customerId, benefit);
            }
        }
        return membership(actor, customerId, id);
    }

    public Map<String,Object> updateMembership(Actor actor, String membershipId, String match, Map<String,Object> input) {
        allowed(input, Set.of("membershipType","startDate","endDate"));
        var current = db.one("SELECT m.* FROM customer_memberships m WHERE m.organization_id=? AND m.id=?", actor.organizationId(), membershipId);
        permissions.requireCustomerWrite(actor, s(current, "customerId"));
        Writes.checkVersion(match, n(current, "rowVersion"));
        String type = input.containsKey("membershipType") ? requiredText(input.get("membershipType"), "会员类型", 100) : s(current, "membershipType");
        LocalDate start = input.containsKey("startDate") ? dateValue(input.get("startDate"), "开始日期") : LocalDate.parse(s(current, "startDate"));
        LocalDate end = input.containsKey("endDate") ? dateValue(input.get("endDate"), "到期日期") : LocalDate.parse(s(current, "endDate"));
        if (end.isBefore(start)) throw invalid("到期日期不能早于开始日期");
        db.update("UPDATE customer_memberships SET membership_type=?,start_date=?,end_date=?,row_version=row_version+1,"
                + "updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                type, Date.valueOf(start), Date.valueOf(end), actor.organizationId(), membershipId);
        return membership(actor, s(current, "customerId"), membershipId);
    }

    private Map<String,Object> createBenefit(Actor actor, String membershipId, String customerId, Map<String,Object> input) {
        allowed(input, Set.of("name","fulfillmentMode","quotaTotal"));
        permissions.requireCustomerWrite(actor, customerId);
        String name = requiredText(input.get("name"), "权益名称", 120);
        String mode = requiredText(input.get("fulfillmentMode"), "履约方式", 12);
        if (!Set.of("quota","completion").contains(mode)) throw invalid("履约方式无效");
        Integer quota = null;
        if ("quota".equals(mode)) {
            if (!(input.get("quotaTotal") instanceof Number number) || number.intValue() <= 0)
                throw invalid("按次数履约必须设置正整数额度");
            quota = number.intValue();
        }
        String id = Db.id();
        db.update("INSERT INTO membership_benefits(id,organization_id,membership_id,name,fulfillment_mode,quota_total) VALUES(?,?,?,?,?,?)",
                id, actor.organizationId(), membershipId, name, mode, quota);
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("id", id); result.put("name", name); result.put("fulfillmentMode", mode);
        result.put("quotaTotal", quota == null ? 0 : quota); result.put("usedCount", 0);
        result.put("remaining", quota == null ? 0 : quota); result.put("completedOn", null);
        return result;
    }

    public Map<String,Object> addBenefit(Actor actor, String membershipId, Map<String,Object> input) {
        var membership = db.one("SELECT customer_id FROM customer_memberships WHERE organization_id=? AND id=?",
                actor.organizationId(), membershipId);
        createBenefit(actor, membershipId, s(membership, "customerId"), input);
        return membership(actor, s(membership, "customerId"), membershipId);
    }

    public void requireBenefitWrite(Actor actor, String benefitId) {
        var row = db.find("SELECT m.customer_id FROM membership_benefits b JOIN customer_memberships m "
                + "ON m.organization_id=b.organization_id AND m.id=b.membership_id WHERE b.organization_id=? AND b.id=?",
                actor.organizationId(), benefitId);
        if (row == null) throw new ApiException(404, "NOT_FOUND", "权益不存在");
        permissions.requireCustomerWrite(actor, s(row, "customerId"));
    }

    public Map<String,Object> fulfillBenefit(Actor actor, String benefitId, Map<String,Object> input) {
        allowed(input, Set.of("occurredOn","amount"));
        requireBenefitWrite(actor, benefitId);
        var context = db.one("SELECT b.*,m.customer_id,m.start_date,m.end_date FROM membership_benefits b "
                + "JOIN customer_memberships m ON m.organization_id=b.organization_id AND m.id=b.membership_id "
                + "WHERE b.organization_id=? AND b.id=? FOR UPDATE", actor.organizationId(), benefitId);
        LocalDate occurred = dateValue(input.get("occurredOn"), "发生日期");
        LocalDate start = LocalDate.parse(s(context, "startDate")), end = LocalDate.parse(s(context, "endDate"));
        if (occurred.isBefore(start) || occurred.isAfter(end)) throw invalid("履约日期必须在会员有效期内");
        if (occurred.isAfter(today(actor))) throw invalid("履约日期不能晚于公司今天");
        String mode = s(context, "fulfillmentMode");
        if ("quota".equals(mode)) {
            int amount = input.get("amount") instanceof Number number ? number.intValue() : 1;
            if (amount <= 0) throw invalid("使用次数必须为正整数");
            long used = n(context, "usedCount"), total = n(context, "quotaTotal");
            if (used + amount > total) throw new ApiException(409, "QUOTA_EXCEEDED", "使用次数不能超过权益额度");
            db.update("INSERT INTO benefit_fulfillments(id,organization_id,benefit_id,occurred_on,action,amount,created_by) VALUES(?,?,?,?,?,?,?)",
                    Db.id(), actor.organizationId(), benefitId, Date.valueOf(occurred), "use", amount, actor.id());
            db.update("UPDATE membership_benefits SET used_count=used_count+?,row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) "
                    + "WHERE organization_id=? AND id=?", amount, actor.organizationId(), benefitId);
        } else {
            if (context.get("completedOn") != null) throw new ApiException(409, "ALREADY_COMPLETED", "该权益已完成");
            db.update("INSERT INTO benefit_fulfillments(id,organization_id,benefit_id,occurred_on,action,amount,created_by) VALUES(?,?,?,?,?,0,?)",
                    Db.id(), actor.organizationId(), benefitId, Date.valueOf(occurred), "complete", actor.id());
            db.update("UPDATE membership_benefits SET completed_on=?,row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) "
                    + "WHERE organization_id=? AND id=?", Date.valueOf(occurred), actor.organizationId(), benefitId);
        }
        return benefit(actor.organizationId(), benefitId);
    }

    private Map<String,Object> membership(Actor actor, String customerId, String membershipId) {
        permissions.requireCustomerRead(actor, customerId);
        var row = db.find("SELECT id,customer_id,membership_type,start_date,end_date,row_version,created_at,updated_at "
                + "FROM customer_memberships WHERE organization_id=? AND id=? AND deleted_at IS NULL", actor.organizationId(), membershipId);
        if (row == null) throw new ApiException(404, "NOT_FOUND", "会员资格不存在");
        return decorateMembership(actor.organizationId(), row, today(actor));
    }

    private List<Map<String,Object>> memberships(String organizationId, String customerId, LocalDate today) {
        return db.list("SELECT id,customer_id,membership_type,start_date,end_date,row_version,created_at,updated_at "
                        + "FROM customer_memberships WHERE organization_id=? AND customer_id=? AND deleted_at IS NULL "
                        + "ORDER BY start_date DESC,id", organizationId, customerId).stream().map(row -> decorateMembership(organizationId, row, today)).toList();
    }

    private Map<String,Object> decorateMembership(String organizationId, Map<String,Object> row, LocalDate today) {
        Map<String,Object> result = new LinkedHashMap<>(row);
        LocalDate start = LocalDate.parse(s(row, "startDate")), end = LocalDate.parse(s(row, "endDate"));
        result.put("status", today.isBefore(start) ? "not_started" : today.isAfter(end) ? "expired" : "active");
        List<Map<String,Object>> benefits = new ArrayList<>();
        for (var benefit : db.list("SELECT id,name,fulfillment_mode,quota_total,used_count,completed_on,row_version "
                + "FROM membership_benefits WHERE organization_id=? AND membership_id=? AND deleted_at IS NULL "
                + "ORDER BY created_at,id", organizationId, s(row, "id"))) {
            Map<String,Object> item = new LinkedHashMap<>(benefit);
            item.put("remaining", benefit.get("quotaTotal") == null ? 0 : n(benefit, "quotaTotal") - n(benefit, "usedCount"));
            item.put("fulfillments", db.list("SELECT id,occurred_on,action,amount,created_at FROM benefit_fulfillments "
                    + "WHERE organization_id=? AND benefit_id=? ORDER BY occurred_on,created_at", organizationId, s(benefit, "id")));
            benefits.add(item);
        }
        result.put("benefits", benefits);
        return result;
    }

    private Map<String,Object> benefit(String organizationId, String benefitId) {
        var row = db.one("SELECT id,name,fulfillment_mode,quota_total,used_count,completed_on,row_version FROM membership_benefits "
                + "WHERE organization_id=? AND id=? AND deleted_at IS NULL", organizationId, benefitId);
        Map<String,Object> result = new LinkedHashMap<>(row);
        result.put("remaining", row.get("quotaTotal") == null ? 0 : n(row, "quotaTotal") - n(row, "usedCount"));
        result.put("fulfillments", db.list("SELECT id,occurred_on,action,amount,created_at FROM benefit_fulfillments "
                + "WHERE organization_id=? AND benefit_id=? ORDER BY occurred_on,created_at", organizationId, benefitId));
        return result;
    }

    private List<Map<String,Object>> businessRecordHistory(Actor actor, BusinessPermissions.Scope scope, String customerId) {
        StringBuilder where = new StringBuilder(" WHERE b.organization_id=?");
        List<Object> args = new ArrayList<>(); args.add(actor.organizationId());
        appendVisibility(where, args, actor.organizationId(), scope, "b");
        where.append(" AND EXISTS(SELECT 1 FROM business_record_customers x WHERE x.organization_id=b.organization_id "
                + "AND x.business_id=b.id AND x.customer_id=?)");
        args.add(customerId);
        return db.list("SELECT b.id,b.title,b.business_type,b.business_date,b.status,b.owner_employee_id,"
                        + "b.row_version,b.created_at,b.updated_at,o.display_name AS owner_name FROM business_records b "
                        + "JOIN users o ON o.organization_id=b.organization_id AND o.id=b.owner_employee_id" + where
                        + " ORDER BY b.business_date DESC,b.id", args.toArray()).stream()
                .map(row -> decorateBusiness(actor.organizationId(), row)).toList();
    }

    private Map<String,Object> decorateBusiness(String organizationId, Map<String,Object> row) {
        Map<String,Object> result = new LinkedHashMap<>(row);
        String id = s(row, "id");
        result.put("customers", db.list("SELECT c.id,c.name,c.kind FROM business_record_customers bc "
                + "JOIN customers c ON c.organization_id=bc.organization_id AND c.id=bc.customer_id "
                + "WHERE bc.organization_id=? AND bc.business_id=? ORDER BY c.name,c.id", organizationId, id));
        result.put("participants", db.list("SELECT u.id,u.display_name FROM business_record_participants p "
                + "JOIN users u ON u.organization_id=p.organization_id AND u.id=p.employee_id "
                + "WHERE p.organization_id=? AND p.business_id=? ORDER BY u.display_name,u.id", organizationId, id));
        return result;
    }

    private void appendVisibility(StringBuilder where, List<Object> args, String organizationId,
                                  BusinessPermissions.Scope scope, String alias) {
        if (scope.all()) return;
        if (scope.customerIds().isEmpty()) {
            where.append(" AND 1=0");
            return;
        }
        where.append(" AND ").append(alias).append(".id NOT IN (SELECT x.business_id FROM business_record_customers x "
                + "WHERE x.organization_id=? AND x.customer_id NOT IN (").append(placeholders(scope.customerIds().size())).append("))");
        args.add(organizationId); args.addAll(scope.customerIds());
    }

    private void replaceCustomers(String organizationId, String businessId, List<String> customerIds) {
        db.update("DELETE FROM business_record_customers WHERE organization_id=? AND business_id=?", organizationId, businessId);
        for (String customerId : customerIds) {
            db.update("INSERT INTO business_record_customers(organization_id,business_id,customer_id) VALUES(?,?,?)",
                    organizationId, businessId, customerId);
        }
    }

    private void replaceParticipants(String organizationId, String businessId, List<String> participants) {
        db.update("DELETE FROM business_record_participants WHERE organization_id=? AND business_id=?", organizationId, businessId);
        for (String participant : participants) {
            db.update("INSERT INTO business_record_participants(organization_id,business_id,employee_id) VALUES(?,?,?)",
                    organizationId, businessId, participant);
        }
    }

    private void freezeContributions(String organizationId, String businessId, String owner,
                                     List<String> participants, LocalDate date, String type) {
        db.update("DELETE FROM business_contributions WHERE organization_id=? AND business_id=?", organizationId, businessId);
        db.update("INSERT INTO business_contributions(organization_id,business_id,employee_id,contribution_role,business_date,business_type) VALUES(?,?,?,?,?,?)",
                organizationId, businessId, owner, "owner", Date.valueOf(date), type);
        for (String participant : participants) {
            db.update("INSERT INTO business_contributions(organization_id,business_id,employee_id,contribution_role,business_date,business_type) VALUES(?,?,?,?,?,?)",
                    organizationId, businessId, participant, "participant", Date.valueOf(date), type);
        }
    }

    private List<String> customerIds(String organizationId, String businessId) {
        return db.list("SELECT customer_id FROM business_record_customers WHERE organization_id=? AND business_id=? ORDER BY customer_id",
                organizationId, businessId).stream().map(row -> s(row, "customerId")).toList();
    }

    private List<String> participantIds(String organizationId, String businessId) {
        return db.list("SELECT employee_id FROM business_record_participants WHERE organization_id=? AND business_id=? ORDER BY employee_id",
                organizationId, businessId).stream().map(row -> s(row, "employeeId")).toList();
    }

    private void validateRoster(Actor actor, String owner, List<String> participants, boolean requireEffective) {
        if (participants.contains(owner)) throw invalid("主责不能重复列入参与人");
        Set<String> unique = new LinkedHashSet<>(participants);
        if (unique.size() != participants.size()) throw invalid("参与人不能重复");
        if (!requireEffective) return;
        for (String id : concat(owner, participants)) {
            var row = db.find("SELECT u.active AS employee_active,p.active AS principal_active,ep.employee_id "
                    + "FROM users u JOIN principals p ON p.organization_id=u.organization_id AND p.id=u.id "
                    + "AND p.account_type='employee' JOIN employee_placements ep ON ep.organization_id=u.organization_id "
                    + "AND ep.employee_id=u.id WHERE u.organization_id=? AND u.id=?", actor.organizationId(), id);
            if (row == null || !enabled(row.get("employeeActive")) || !enabled(row.get("principalActive")))
                throw invalid("业务主责和参与人必须是本公司有效员工");
        }
    }

    private void requireCustomers(String organizationId, List<String> customerIds) {
        for (String id : customerIds) {
            if (db.find("SELECT id FROM customers WHERE organization_id=? AND id=?", organizationId, id) == null)
                throw invalid("所选客户不存在");
        }
    }

    private List<Map<String,Object>> contacts(String organizationId, String customerId) {
        return db.list("SELECT id,customer_id,name,title,phone,email,row_version FROM customer_contacts "
                + "WHERE organization_id=? AND customer_id=? AND deleted_at IS NULL ORDER BY created_at,id", organizationId, customerId);
    }

    private void requireCompany(String customerId, String organizationId) {
        var row = db.one("SELECT kind FROM customers WHERE organization_id=? AND id=?", organizationId, customerId);
        if (!"company".equals(s(row, "kind"))) throw invalid("只有企业客户可以维护联系人");
    }

    private LocalDate today(Actor actor) {
        String zone = s(db.one("SELECT time_zone FROM organizations WHERE id=?", actor.organizationId()), "timeZone");
        return clock.instant().atZone(ZoneId.of(zone)).toLocalDate();
    }

    private static boolean enabled(Object value) {
        return Boolean.TRUE.equals(value) || value instanceof Number number && number.intValue() == 1;
    }

    private static List<String> concat(String owner, List<String> participants) {
        List<String> result = new ArrayList<>(); result.add(owner); result.addAll(participants); return result;
    }

    private static List<String> employeeIds(Object raw) {
        List<String> result = new ArrayList<>();
        for (Object value : list(raw)) {
            if (!(value instanceof String id) || id.isBlank()) throw invalid("员工标识无效");
            result.add(id);
        }
        return result;
    }

    private static List<String> customerIds(Object raw) {
        List<String> result = new ArrayList<>();
        for (Object value : list(raw)) {
            if (!(value instanceof String id) || id.isBlank()) throw invalid("客户标识无效");
            result.add(id);
        }
        if (new LinkedHashSet<>(result).size() != result.size()) throw invalid("客户不能重复关联");
        return result;
    }

    private static List<Object> list(Object raw) {
        if (raw == null) return List.of();
        if (!(raw instanceof List<?> values)) throw invalid("列表格式不正确");
        return new ArrayList<>(values);
    }

    private static void allowed(Map<String,Object> input, Set<String> keys) {
        if (!keys.containsAll(input.keySet())) throw invalid("请求含不支持的字段");
    }

    private static String trim(String value, int max, String label) {
        if (value == null) return null;
        String text = value.strip();
        if (text.isEmpty()) return null;
        if (text.length() > max) throw invalid(label + "最多" + max + "字");
        return text;
    }

    private static String requiredText(Object value, String label, int max) {
        String text = value == null ? null : value.toString().strip();
        if (text == null || text.isEmpty()) throw invalid("请填写" + label);
        if (text.length() > max) throw invalid(label + "最多" + max + "字");
        return text;
    }

    private static String optionalText(Object value, String label, int max) {
        if (value == null) return null;
        String text = value.toString().strip();
        if (text.isEmpty()) return null;
        if (text.length() > max) throw invalid(label + "最多" + max + "字");
        return text;
    }

    private static void putText(List<String> sets, List<Object> args, String column, Object value,
                                boolean required, int max, String label) {
        if (value == null) {
            if (required) throw invalid("请填写" + label);
            sets.add(column + "=NULL"); return;
        }
        String text = value.toString().strip();
        if (text.isEmpty()) {
            if (required) throw invalid("请填写" + label);
            sets.add(column + "=NULL"); return;
        }
        if (text.length() > max) throw invalid(label + "最多" + max + "字");
        sets.add(column + "=?"); args.add(text);
    }

    private static LocalDate date(String value, String label) {
        if (value == null || value.isBlank()) return null;
        try { return LocalDate.parse(value); }
        catch (RuntimeException error) { throw invalid(label + "格式不正确"); }
    }

    private static LocalDate dateValue(Object value, String label) {
        try { return LocalDate.parse(requiredText(value, label, 10)); }
        catch (ApiException error) { throw error; }
        catch (RuntimeException error) { throw invalid(label + "格式不正确"); }
    }

    private static int limit(String raw) {
        if (raw == null || raw.isBlank()) return 50;
        try {
            int value = Integer.parseInt(raw);
            if (value < 1 || value > 100) throw new NumberFormatException();
            return value;
        } catch (NumberFormatException error) { throw invalid("分页大小须为1至100"); }
    }

    private static int offset(String raw) {
        if (raw == null || raw.isBlank()) return 0;
        try {
            int value = Integer.parseInt(raw);
            if (value < 0) throw new NumberFormatException();
            return value;
        } catch (NumberFormatException error) { throw invalid("分页位置无效"); }
    }

    private static String placeholders(int count) {
        return String.join(",", Collections.nCopies(count, "?"));
    }

    private static String typeLabel(String type) {
        return switch (type) {
            case "order" -> "订单";
            case "annual_pass" -> "年卡";
            case "service" -> "会员服务";
            case "visit" -> "企业参访";
            case "salon" -> "沙龙";
            default -> "其他业务";
        };
    }

    private static ApiException invalid(String message) {
        return new ApiException(400, "INVALID_INPUT", message);
    }
}
