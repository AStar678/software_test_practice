package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import cn.pandora.common.Writes;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.sql.Date;
import java.sql.Timestamp;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.format.DateTimeParseException;
import java.util.*;

import static cn.pandora.common.Db.n;
import static cn.pandora.common.Db.s;

/**
 * Customer profile, contact, source-card and membership projection. The authorization checks run
 * before any row is forced into a response: a list search, a count or a field value never uses a
 * field the caller cannot currently read.
 */
@Service
public class CrmService {
    private static final Set<String> MEMBERSHIP_SOURCES = Set.of("annual_pass", "membership_service");
    private static final Set<String> PROFILE_KEYS = Set.copyOf(CrmPermissions.PROFILE_FIELDS);
    private static final Set<String> CONTACT_KEYS = Set.copyOf(CrmPermissions.CONTACT_FIELDS);

    private final Db db;
    private final CrmPermissions permissions;
    private final CrmCatalog catalog;
    private final CrmTaskQueryService taskQuery;
    private final CrmFollowUpService followUps;
    private final Clock clock;

    public CrmService(Db db, CrmPermissions permissions, CrmCatalog catalog,
                      CrmTaskQueryService taskQuery, CrmFollowUpService followUps, Clock clock) {
        this.db = db;
        this.permissions = permissions;
        this.catalog = catalog;
        this.taskQuery = taskQuery;
        this.followUps = followUps;
        this.clock = clock;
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
                optional(input.get("phone"), 40, "联系电话"), optional(input.get("email"), 200, "联系邮箱"),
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
            String value = optional(input.get(key), "remarks".equals(key) ? 4000 : ("name".equals(key) ? 200 : ("phone".equals(key) ? 40 : 200)), "客户字段");
            if (key.equals("name") && (value == null || value.isEmpty())) throw invalid("请填写客户名称");
            if (key.equals("kind")
                    && (value == null || !Set.of("personal", "company").contains(value)))
                throw invalid("客户类型无效");
            String previous = s(current, column);
            if (Objects.equals(previous, value)) continue;
            boolean first = previous == null || previous.isEmpty();
            permissions.requireFieldWrite(actor, id, CrmPermissions.PROFILE, "", key, first);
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
                optional(input.get("phone"), 40, "联系人电话"), optional(input.get("email"), 200, "联系人邮箱"));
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
            String value = optional(input.get(key), max, "联系人字段");
            if (key.equals("name") && (value == null || value.isEmpty())) throw invalid("请填写联系人姓名");
            String previous = s(current, key);
            if (Objects.equals(previous, value)) continue;
            permissions.requireFieldWrite(actor, customerId, CrmPermissions.CONTACT, "", key,
                    previous == null || previous.isEmpty());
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

    // ---- Source cards and details.

    public Map<String,Object> putSourceCard(Actor actor, String customerId, String sourceKey,
                                            String match, Map<String,Object> input) {
        permissions.requireEmployee(actor);
        permissions.requireCustomerExists(actor, customerId);
        CrmCatalog.Source source = catalog.source(sourceKey);
        if (source == null) throw new ApiException(404, "SOURCE_NOT_FOUND", "信息卡不存在");
        if (MEMBERSHIP_SOURCES.contains(sourceKey))
            throw invalid("会员信息卡通过会员资格和权益维护，不能直接填写摘要");
        if (input.isEmpty()) throw invalid("请提供需要保存的内容");
        Map<String,CrmCatalog.Field> definitions = new LinkedHashMap<>();
        for (var field : catalog.fields(sourceKey)) definitions.put(field.key(), field);
        var card = db.find("SELECT * FROM customer_source_cards WHERE organization_id=? AND customer_id=? AND source_key=?",
                actor.organizationId(), customerId, sourceKey);
        boolean creating = card == null;
        if (creating) {
            permissions.requireCollection(actor, customerId, CrmPermissions.SOURCE, sourceKey, CrmPermissions.CREATE);
        } else {
            Writes.checkVersion(match, n(card, "rowVersion"));
        }
        Map<String,Object> merged = creating ? new LinkedHashMap<>()
                : new LinkedHashMap<>(db.parse(s(card, "summaryJson")));
        for (var entry : input.entrySet()) {
            String key = entry.getKey();
            var definition = definitions.get(key);
            if (definition == null) throw invalid("信息卡字段不存在：" + key);
            if (!"summary".equals(definition.section())) throw invalid("该字段不是摘要字段：" + key);
            if (definition.readOnly()) throw invalid("该字段只读：" + definition.header());
            Object value = normalize(definition, entry.getValue());
            Object previous = merged.get(key);
            if (Objects.equals(previous, value)) continue;
            boolean first = previous == null || (previous instanceof String text && text.isEmpty());
            permissions.requireFieldWrite(actor, customerId, CrmPermissions.SOURCE, sourceKey, key, first);
            if (value == null) merged.remove(key); else merged.put(key, value);
        }
        if (creating) {
            db.update("INSERT INTO customer_source_cards(organization_id,id,customer_id,source_key,summary_json,created_by) "
                            + "VALUES(?,?,?,?,?,?)", actor.organizationId(), Db.id(), customerId, sourceKey,
                    db.json(merged), actor.id());
        } else {
            db.update("UPDATE customer_source_cards SET summary_json=?,row_version=row_version+1,"
                    + "updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                    db.json(merged), actor.organizationId(), s(card, "id"));
        }
        var fresh = db.find("SELECT * FROM customer_source_cards WHERE organization_id=? AND customer_id=? AND source_key=?",
                actor.organizationId(), customerId, sourceKey);
        return Map.of("customerId", customerId, "sourceKey", sourceKey, "rowVersion", n(fresh, "rowVersion"));
    }

    public Map<String,Object> createDetail(Actor actor, String customerId, String sourceKey, Map<String,Object> input) {
        permissions.requireEmployee(actor);
        permissions.requireCustomerExists(actor, customerId);
        CrmCatalog.Source source = catalog.source(sourceKey);
        if (source == null) throw new ApiException(404, "SOURCE_NOT_FOUND", "信息卡不存在");
        permissions.requireCollection(actor, customerId, CrmPermissions.SOURCE, sourceKey, CrmPermissions.CREATE);
        String detailKey = required(input.get("detailKey"), "明细键", 120);
        Map<String,CrmCatalog.Field> definitions = detailDefinitions(sourceKey);
        Map<String,Object> data = new LinkedHashMap<>();
        for (var entry : input.entrySet()) {
            if ("detailKey".equals(entry.getKey())) continue;
            var definition = definitions.get(entry.getKey());
            if (definition == null || !"detail".equals(definition.section()))
                throw invalid("明细字段不存在：" + entry.getKey());
            if (definition.readOnly()) throw invalid("该字段只读：" + definition.header());
            Object value = normalize(definition, entry.getValue());
            permissions.requireFieldWrite(actor, customerId, CrmPermissions.SOURCE, sourceKey, definition.key(), true);
            if (value != null) data.put(definition.key(), value);
        }
        if (data.isEmpty()) throw invalid("请提供至少一项明细内容");
        var card = db.find("SELECT * FROM customer_source_cards WHERE organization_id=? AND customer_id=? AND source_key=?",
                actor.organizationId(), customerId, sourceKey);
        if (card == null) {
            db.update("INSERT INTO customer_source_cards(organization_id,id,customer_id,source_key,summary_json,created_by) "
                            + "VALUES(?,?,?,?,?,?)", actor.organizationId(), Db.id(), customerId, sourceKey, "{}", actor.id());
            card = db.one("SELECT * FROM customer_source_cards WHERE organization_id=? AND customer_id=? AND source_key=?",
                    actor.organizationId(), customerId, sourceKey);
        }
        if (db.find("SELECT id,deleted_at FROM customer_source_details WHERE organization_id=? AND card_id=? AND detail_key=?",
                actor.organizationId(), s(card, "id"), detailKey) != null)
            throw new ApiException(409, "DETAIL_EXISTS", "该来源明细键已存在或被删除");
        String id = Db.id();
        db.update("INSERT INTO customer_source_details(organization_id,id,card_id,detail_key,data_json,created_by) "
                        + "VALUES(?,?,?,?,?,?)", actor.organizationId(), id, s(card, "id"), detailKey,
                db.json(data), actor.id());
        var fresh = db.find("SELECT * FROM customer_source_details WHERE organization_id=? AND id=?",
                actor.organizationId(), id);
        return detailResult(actor, customerId, source, fresh);
    }

    public Map<String,Object> updateDetail(Actor actor, String detailId, String match, Map<String,Object> input) {
        permissions.requireEmployee(actor);
        var context = detailContext(actor.organizationId(), detailId);
        if (context == null || context.get("deletedAt") != null)
            throw new ApiException(404, "DETAIL_NOT_FOUND", "明细不存在");
        String customerId = s(context, "customerId"), sourceKey = s(context, "sourceKey");
        Writes.checkVersion(match, n(context, "rowVersion"));
        if (input.isEmpty()) throw invalid("请提供需要修改的内容");
        Map<String,CrmCatalog.Field> definitions = detailDefinitions(sourceKey);
        Map<String,Object> data = new LinkedHashMap<>(db.parse(s(context, "dataJson")));
        for (var entry : input.entrySet()) {
            var definition = definitions.get(entry.getKey());
            if (definition == null) throw invalid("明细字段不存在：" + entry.getKey());
            if (definition.readOnly()) throw invalid("该字段只读：" + definition.header());
            Object value = normalize(definition, entry.getValue());
            Object previous = data.get(definition.key());
            if (Objects.equals(previous, value)) continue;
            boolean first = previous == null || (previous instanceof String text && text.isEmpty());
            permissions.requireFieldWrite(actor, customerId, CrmPermissions.SOURCE, sourceKey, definition.key(), first);
            if (value == null) data.remove(definition.key()); else data.put(definition.key(), value);
        }
        db.update("UPDATE customer_source_details SET data_json=?,updated_by=?,row_version=row_version+1,"
                        + "updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                db.json(data), actor.id(), actor.organizationId(), detailId);
        var fresh = db.find("SELECT * FROM customer_source_details WHERE organization_id=? AND id=?",
                actor.organizationId(), detailId);
        CrmCatalog.Source source = catalog.source(sourceKey);
        return detailResult(actor, customerId, source, fresh);
    }

    public Map<String,Object> deleteDetail(Actor actor, String detailId) {
        permissions.requireEmployee(actor);
        var context = detailContext(actor.organizationId(), detailId);
        if (context == null || context.get("deletedAt") != null)
            throw new ApiException(404, "DETAIL_NOT_FOUND", "明细不存在");
        String customerId = s(context, "customerId"), sourceKey = s(context, "sourceKey");
        permissions.requireCollection(actor, customerId, CrmPermissions.SOURCE, sourceKey, CrmPermissions.DELETE);
        db.update("UPDATE customer_source_details SET deleted_at=UTC_TIMESTAMP(6),deleted_by=?,"
                        + "row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                actor.id(), actor.organizationId(), detailId);
        recordAudit(actor, "source_detail", detailId, customerId, context);
        return Map.of("id", detailId, "customerId", customerId, "deleted", true);
    }

    // ---- Membership and fulfillment.

    public Map<String,Object> createMembership(Actor actor, String customerId, Map<String,Object> input) {
        permissions.requireEmployee(actor);
        permissions.requireCustomerExists(actor, customerId);
        allowed(input, Set.of("sourceKey", "membershipType", "startDate", "endDate"));
        String sourceKey = input.get("sourceKey") instanceof String value && !value.isBlank()
                ? value.strip() : "membership_service";
        if (!MEMBERSHIP_SOURCES.contains(sourceKey)) throw invalid("会员信息卡无效");
        CrmCatalog.Source source = catalog.source(sourceKey);
        if (source == null) throw new ApiException(404, "SOURCE_NOT_FOUND", "信息卡不存在");
        permissions.requireCollection(actor, customerId, CrmPermissions.SOURCE, sourceKey, CrmPermissions.CREATE);
        String type = required(input.get("membershipType"), "会员类型", 100);
        LocalDate start = dateValue(input.get("startDate"), "开始日期");
        LocalDate end = dateValue(input.get("endDate"), "到期日期");
        if (end.isBefore(start)) throw invalid("到期日期不能早于开始日期");
        for (String key : List.of("membership_type", "start_date", "end_date"))
            permissions.requireFieldWrite(actor, customerId, CrmPermissions.SOURCE, sourceKey, key, true);
        String id = Db.id();
        db.update("INSERT INTO customer_memberships(id,organization_id,customer_id,source_key,membership_type,"
                        + "start_date,end_date,created_by) VALUES(?,?,?,?,?,?,?,?)",
                id, actor.organizationId(), customerId, sourceKey, type, Date.valueOf(start), Date.valueOf(end), actor.id());
        return membershipResult(actor, customerId, sourceKey, id);
    }

    public Map<String,Object> updateMembership(Actor actor, String membershipId, String match, Map<String,Object> input) {
        permissions.requireEmployee(actor);
        allowed(input, Set.of("membershipType", "startDate", "endDate"));
        var current = db.find("SELECT * FROM customer_memberships WHERE organization_id=? AND id=?",
                actor.organizationId(), membershipId);
        if (current == null || current.get("deletedAt") != null)
            throw new ApiException(404, "MEMBERSHIP_NOT_FOUND", "会员资格不存在");
        String customerId = s(current, "customerId"), sourceKey = s(current, "sourceKey");
        Writes.checkVersion(match, n(current, "rowVersion"));
        if (input.isEmpty()) throw invalid("请提供需要修改的内容");
        List<String> sets = new ArrayList<>(); List<Object> args = new ArrayList<>();
        if (input.containsKey("membershipType")) {
            String value = required(input.get("membershipType"), "会员类型", 100);
            if (!Objects.equals(value, s(current, "membershipType"))) {
                permissions.requireFieldWrite(actor, customerId, CrmPermissions.SOURCE, sourceKey, "membership_type", false);
                sets.add("membership_type=?"); args.add(value);
            }
        }
        LocalDate start = input.containsKey("startDate") ? dateValue(input.get("startDate"), "开始日期")
                : LocalDate.parse(s(current, "startDate"));
        LocalDate end = input.containsKey("endDate") ? dateValue(input.get("endDate"), "到期日期")
                : LocalDate.parse(s(current, "endDate"));
        if (end.isBefore(start)) throw invalid("到期日期不能早于开始日期");
        if (input.containsKey("startDate") && !start.equals(LocalDate.parse(s(current, "startDate")))) {
            permissions.requireFieldWrite(actor, customerId, CrmPermissions.SOURCE, sourceKey, "start_date", false);
            sets.add("start_date=?"); args.add(Date.valueOf(start));
        }
        if (input.containsKey("endDate") && !end.equals(LocalDate.parse(s(current, "endDate")))) {
            permissions.requireFieldWrite(actor, customerId, CrmPermissions.SOURCE, sourceKey, "end_date", false);
            sets.add("end_date=?"); args.add(Date.valueOf(end));
        }
        if (sets.isEmpty()) throw invalid("请提供需要修改的内容");
        args.add(actor.organizationId()); args.add(membershipId);
        db.update("UPDATE customer_memberships SET " + String.join(",", sets)
                + ",row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?", args.toArray());
        return membershipResult(actor, customerId, sourceKey, membershipId);
    }

    public Map<String,Object> deleteMembership(Actor actor, String membershipId) {
        permissions.requireEmployee(actor);
        var current = db.find("SELECT * FROM customer_memberships WHERE organization_id=? AND id=?",
                actor.organizationId(), membershipId);
        if (current == null || current.get("deletedAt") != null)
            throw new ApiException(404, "MEMBERSHIP_NOT_FOUND", "会员资格不存在");
        String customerId = s(current, "customerId"), sourceKey = s(current, "sourceKey");
        permissions.requireCollection(actor, customerId, CrmPermissions.SOURCE, sourceKey, CrmPermissions.DELETE);
        db.update("UPDATE membership_benefits SET deleted_at=UTC_TIMESTAMP(6),deleted_by=?,"
                + "row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) "
                + "WHERE organization_id=? AND membership_id=? AND deleted_at IS NULL",
                actor.id(), actor.organizationId(), membershipId);
        db.update("UPDATE customer_memberships SET deleted_at=UTC_TIMESTAMP(6),deleted_by=?,"
                        + "row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                actor.id(), actor.organizationId(), membershipId);
        Map<String,Object> snapshot = new LinkedHashMap<>(current);
        snapshot.put("benefits", db.list("SELECT * FROM membership_benefits WHERE organization_id=? AND membership_id=?",
                actor.organizationId(), membershipId));
        recordAudit(actor, "membership", membershipId, customerId, snapshot);
        return Map.of("id", membershipId, "customerId", customerId, "deleted", true);
    }

    public Map<String,Object> addBenefit(Actor actor, String membershipId, Map<String,Object> input) {
        permissions.requireEmployee(actor);
        allowed(input, Set.of("name", "fulfillmentMode", "quotaTotal"));
        var membership = db.find("SELECT * FROM customer_memberships WHERE organization_id=? AND id=?",
                actor.organizationId(), membershipId);
        if (membership == null || membership.get("deletedAt") != null)
            throw new ApiException(404, "MEMBERSHIP_NOT_FOUND", "会员资格不存在");
        String customerId = s(membership, "customerId"), sourceKey = s(membership, "sourceKey");
        permissions.requireCollection(actor, customerId, CrmPermissions.SOURCE, sourceKey, CrmPermissions.CREATE);
        String name = required(input.get("name"), "权益名称", 120);
        String mode = required(input.get("fulfillmentMode"), "履约方式", 12);
        if (!Set.of("quota", "completion").contains(mode)) throw invalid("履约方式无效");
        Integer quota = null;
        if ("quota".equals(mode)) {
            if (!(input.get("quotaTotal") instanceof Number number) || number.intValue() <= 0)
                throw invalid("按次数履约必须设置正整数额度");
            quota = number.intValue();
        }
        permissions.requireFieldWrite(actor, customerId, CrmPermissions.SOURCE, sourceKey, "benefit_name", true);
        permissions.requireFieldWrite(actor, customerId, CrmPermissions.SOURCE, sourceKey, "fulfillment_mode", true);
        if (quota != null) permissions.requireFieldWrite(actor, customerId, CrmPermissions.SOURCE, sourceKey, "quota_total", true);
        String id = Db.id();
        db.update("INSERT INTO membership_benefits(id,organization_id,membership_id,name,fulfillment_mode,quota_total) "
                        + "VALUES(?,?,?,?,?,?)", id, actor.organizationId(), membershipId, name, mode, quota);
        return benefitResult(actor, customerId, sourceKey, id);
    }

    public Map<String,Object> deleteBenefit(Actor actor, String benefitId) {
        permissions.requireEmployee(actor);
        var context = benefitContext(actor.organizationId(), benefitId);
        if (context == null || context.get("deletedAt") != null)
            throw new ApiException(404, "BENEFIT_NOT_FOUND", "权益不存在");
        String customerId = s(context, "customerId"), sourceKey = s(context, "sourceKey");
        permissions.requireCollection(actor, customerId, CrmPermissions.SOURCE, sourceKey, CrmPermissions.DELETE);
        db.update("UPDATE membership_benefits SET deleted_at=UTC_TIMESTAMP(6),deleted_by=?,"
                        + "row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                actor.id(), actor.organizationId(), benefitId);
        recordAudit(actor, "membership_benefit", benefitId, customerId, context);
        return Map.of("id", benefitId, "customerId", customerId, "deleted", true);
    }

    public Map<String,Object> fulfillBenefit(Actor actor, String benefitId, Map<String,Object> input) {
        permissions.requireEmployee(actor);
        allowed(input, Set.of("occurredOn", "amount"));
        var context = benefitContext(actor.organizationId(), benefitId);
        if (context == null || context.get("deletedAt") != null || context.get("membershipDeletedAt") != null)
            throw new ApiException(404, "BENEFIT_NOT_FOUND", "权益不存在");
        String customerId = s(context, "customerId"), sourceKey = s(context, "sourceKey");
        permissions.requireCollection(actor, customerId, CrmPermissions.SOURCE, sourceKey, CrmPermissions.CREATE);
        var locked = db.one("SELECT b.*,m.customer_id,m.start_date,m.end_date FROM membership_benefits b "
                        + "JOIN customer_memberships m ON m.organization_id=b.organization_id AND m.id=b.membership_id "
                        + "WHERE b.organization_id=? AND b.id=? AND b.deleted_at IS NULL AND m.deleted_at IS NULL FOR UPDATE",
                actor.organizationId(), benefitId);
        LocalDate occurred = dateValue(input.get("occurredOn"), "发生日期");
        LocalDate start = LocalDate.parse(s(locked, "startDate")), end = LocalDate.parse(s(locked, "endDate"));
        if (occurred.isBefore(start) || occurred.isAfter(end)) throw invalid("履约日期必须在会员有效期内");
        if (occurred.isAfter(today(actor))) throw invalid("履约日期不能晚于公司今天");
        String mode = s(locked, "fulfillmentMode");
        permissions.requireFieldWrite(actor, customerId, CrmPermissions.SOURCE, sourceKey, "fulfillment_occurred_on", true);
        if ("quota".equals(mode)) {
            Object rawAmount = input.get("amount");
            if (rawAmount != null && !(rawAmount instanceof Number) && !rawAmount.toString().strip().matches("-?\\d+"))
                throw invalid("使用次数必须为正整数");
            int amount = rawAmount instanceof Number number ? number.intValue()
                    : rawAmount == null ? 1 : Integer.parseInt(rawAmount.toString().strip());
            if (amount <= 0) throw invalid("使用次数必须为正整数");
            permissions.requireFieldWrite(actor, customerId, CrmPermissions.SOURCE, sourceKey, "fulfillment_amount", true);
            long used = n(locked, "usedCount"), total = n(locked, "quotaTotal");
            if (used + amount > total) throw new ApiException(409, "QUOTA_EXCEEDED", "使用次数不能超过权益额度");
            db.update("INSERT INTO benefit_fulfillments(id,organization_id,benefit_id,occurred_on,action,amount,created_by) "
                            + "VALUES(?,?,?,?,?,?,?)", Db.id(), actor.organizationId(), benefitId,
                    Date.valueOf(occurred), "use", amount, actor.id());
            db.update("UPDATE membership_benefits SET used_count=used_count+?,row_version=row_version+1,"
                    + "updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                    amount, actor.organizationId(), benefitId);
        } else {
            if (locked.get("completedOn") != null) throw new ApiException(409, "ALREADY_COMPLETED", "该权益已完成");
            db.update("INSERT INTO benefit_fulfillments(id,organization_id,benefit_id,occurred_on,action,amount,created_by) "
                            + "VALUES(?,?,?,?,?,0,?)", Db.id(), actor.organizationId(), benefitId,
                    Date.valueOf(occurred), "complete", actor.id());
            db.update("UPDATE membership_benefits SET completed_on=?,row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) "
                    + "WHERE organization_id=? AND id=?", Date.valueOf(occurred), actor.organizationId(), benefitId);
        }
        return benefitResult(actor, customerId, sourceKey, benefitId);
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> audit(Actor actor, String customerId) {
        permissions.requireFounder(actor);
        permissions.requireCustomerExists(actor, customerId);
        List<Map<String,Object>> items = db.list("SELECT a.id,a.object_type,a.object_id,a.action,a.snapshot_json,"
                        + "a.created_at,u.display_name AS actor_name FROM crm_record_audit a "
                        + "LEFT JOIN users u ON u.organization_id=a.organization_id AND u.id=a.actor_id "
                        + "WHERE a.organization_id=? AND a.customer_id=? ORDER BY a.created_at DESC,a.id DESC",
                actor.organizationId(), customerId);
        return Map.of("items", items);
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

    public void requireDetailAuthority(Actor actor, String detailId) {
        var row = detailContext(actor.organizationId(), detailId);
        if (row == null || row.get("deletedAt") != null)
            throw new ApiException(404, "DETAIL_NOT_FOUND", "明细不存在");
        requireAnyCustomerAuthority(actor, s(row, "customerId"));
    }

    public void requireMembershipAuthority(Actor actor, String membershipId) {
        var row = db.find("SELECT customer_id,deleted_at FROM customer_memberships WHERE organization_id=? AND id=?",
                actor.organizationId(), membershipId);
        if (row == null || row.get("deletedAt") != null)
            throw new ApiException(404, "MEMBERSHIP_NOT_FOUND", "会员资格不存在");
        requireAnyCustomerAuthority(actor, s(row, "customerId"));
    }

    public void requireBenefitAuthority(Actor actor, String benefitId) {
        var row = benefitContext(actor.organizationId(), benefitId);
        if (row == null || row.get("deletedAt") != null)
            throw new ApiException(404, "BENEFIT_NOT_FOUND", "权益不存在");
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
            if (readable(profile, key)) {
                result.put(key, row.get(key));
            }
        }
        result.put("readableProfileFields", profile == null ? CrmPermissions.PROFILE_READ_FIELDS : new ArrayList<>(profile));
        result.put("contacts", projectContacts(actor, customerId));
        result.put("sources", projectSources(actor, customerId));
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

    private List<Map<String,Object>> projectSources(Actor actor, String customerId) {
        List<Map<String,Object>> result = new ArrayList<>();
        for (var source : catalog.sources()) {
            Set<String> read = permissions.readableFields(actor, customerId, CrmPermissions.SOURCE, source.key());
            if (read != null && read.isEmpty()) continue;
            var card = db.find("SELECT * FROM customer_source_cards WHERE organization_id=? AND customer_id=? AND source_key=?",
                    actor.organizationId(), customerId, source.key());
            List<Map<String,Object>> details = card == null ? List.of()
                    : db.list("SELECT * FROM customer_source_details WHERE organization_id=? AND card_id=? "
                    + "AND deleted_at IS NULL ORDER BY created_at,id", actor.organizationId(), s(card, "id"));
            List<Map<String,Object>> memberships = db.list("SELECT * FROM customer_memberships WHERE organization_id=? "
                            + "AND customer_id=? AND source_key=? AND deleted_at IS NULL ORDER BY start_date DESC,id",
                    actor.organizationId(), customerId, source.key());
            Map<String,Object> view = cardView(actor, customerId, source, card, details, memberships);
            if (view != null) result.add(view);
        }
        return result;
    }

    private Map<String,Object> cardView(Actor actor, String customerId, CrmCatalog.Source source,
                                        Map<String,Object> card, List<Map<String,Object>> details,
                                        List<Map<String,Object>> memberships) {
        Set<String> read = permissions.readableFields(actor, customerId, CrmPermissions.SOURCE, source.key());
        List<CrmCatalog.Field> fields = catalog.fields(source.key());
        Map<String,Object> summary = card == null ? new LinkedHashMap<>()
                : projectJson(db.parse(s(card, "summaryJson")), fields, "summary", read);
        List<Map<String,Object>> projectedDetails = new ArrayList<>();
        CrmCatalog.Field detailKeyField = fields.stream().filter(CrmCatalog.Field::detailKey).findFirst().orElse(null);
        Map<String, Map<String,Object>> importedIdentifiers = details.isEmpty() ? Map.of()
                : importedIdentifiers(actor.organizationId(), source.key(), s(card, "id"));
        for (var detail : details) {
            String key = s(detail, "detailKey");
            var identifiers = importedIdentifiers.getOrDefault(key, Map.of());
            Map<String,Object> data = new LinkedHashMap<>(identifiers);
            data.putAll(db.parse(s(detail, "dataJson")));
            Map<String,Object> values = projectJson(data, fields, "detail", read);
            for (String identifier : identifiers.keySet()) {
                if (readable(read, identifier) && fields.stream().anyMatch(field -> identifier.equals(field.key()))) {
                    values.putIfAbsent(identifier, data.get(identifier));
                }
            }
            if (read != null && values.isEmpty()) continue;
            Map<String,Object> item = new LinkedHashMap<>();
            item.put("id", s(detail, "id"));
            if (identifiers.keySet().stream().anyMatch(field -> Objects.equals(key, values.get(field)))
                    || (detailKeyField != null && Objects.equals(key, values.get(detailKeyField.key()))))
                item.put("detailKey", key);
            item.put("rowVersion", n(detail, "rowVersion"));
            item.put("fields", values);
            projectedDetails.add(item);
        }
        Object latestOrderStatus = null;
        if ("store".equals(source.key()) && !projectedDetails.isEmpty() && readable(read, "ordered_at")) {
            ZoneId zone = companyZone(actor);
            projectedDetails.sort(Comparator.comparing(detail -> orderPlacement(detail, zone),
                    Comparator.nullsLast(Comparator.reverseOrder())));
            var latest = projectedDetails.getFirst();
            if (orderPlacement(latest, zone) != null && latest.get("fields") instanceof Map<?,?> values)
                latestOrderStatus = values.get("order_status");
        }
        List<Map<String,Object>> projectedMemberships = new ArrayList<>();
        if (!memberships.isEmpty()) {
            LocalDate today = today(actor);
            for (var membership : memberships) {
                Map<String,Object> node = projectMembership(actor, customerId, source.key(), membership, read, today);
                if (node != null) projectedMemberships.add(node);
            }
        }
        List<Map<String,Object>> legacyHistory = new ArrayList<>();
        if (read == null || !read.isEmpty()) {
            for (var record : db.list("SELECT b.id,b.title,b.business_date AS business_date,b.status "
                            + "FROM business_records b JOIN business_record_customers bc "
                            + "ON bc.organization_id=b.organization_id AND bc.business_id=b.id "
                            + "WHERE bc.organization_id=? AND bc.customer_id=? AND "
                            + "CASE b.business_type WHEN 'order' THEN 'store' "
                            + "WHEN 'annual_pass' THEN 'annual_pass' WHEN 'service' THEN 'membership_service' "
                            + "WHEN 'visit' THEN 'visit' WHEN 'salon' THEN 'salon' ELSE 'other' END=? "
                            + "ORDER BY b.business_date DESC,b.id",
                    actor.organizationId(), customerId, source.key())) {
                Map<String,Object> historical = new LinkedHashMap<>();
                historical.put("id", s(record, "id"));
                if (readable(read, "record_title")) historical.put("title", s(record, "title"));
                if (readable(read, "record_date")) historical.put("businessDate", s(record, "businessDate"));
                if (readable(read, "record_status")) historical.put("status", s(record, "status"));
                if (read == null) historical.put("contributions", db.list(
                        "SELECT bc.contribution_role AS role,u.display_name AS employee_name "
                        + "FROM business_contributions bc JOIN users u "
                        + "ON u.organization_id=bc.organization_id AND u.id=bc.employee_id "
                        + "WHERE bc.organization_id=? AND bc.business_id=? "
                        + "ORDER BY bc.contribution_role,u.display_name",
                        actor.organizationId(), s(record, "id")));
                if (historical.size() > 1) legacyHistory.add(historical);
            }
        }
        if (summary.isEmpty() && projectedDetails.isEmpty() && projectedMemberships.isEmpty()
                && legacyHistory.isEmpty()) return null;
        Map<String,Object> view = new LinkedHashMap<>();
        view.put("sourceKey", source.key());
        view.put("name", source.name());
        view.put("summary", summary);
        if (latestOrderStatus != null) view.put("latestOrderStatus", latestOrderStatus);
        boolean cardReadable = card != null && (read == null || summaryReadable(read, fields));
        view.put("cardId", card == null ? null : s(card, "id"));
        view.put("rowVersion", !cardReadable || card == null ? null : n(card, "rowVersion"));
        Map<String,Object> fieldLabels = new LinkedHashMap<>();
        for (var field : fields) fieldLabels.put(field.key(), field.label());
        view.put("fieldLabels", fieldLabels);
        view.put("details", projectedDetails);
        view.put("memberships", projectedMemberships);
        if (!legacyHistory.isEmpty()) view.put("legacyHistory", legacyHistory);
        return view;
    }

    private Map<String, Map<String,Object>> importedIdentifiers(String organizationId, String sourceKey, String cardId) {
        Map<String, Map<String,Object>> identifiers = new HashMap<>();
        // Early PC imports stored the selected value only in detail_key.
        for (var row : db.list("SELECT DISTINCT r.detail_key,f.field_key FROM crm_import_rows r "
                        + "JOIN crm_import_batches b ON b.organization_id=r.organization_id AND b.id=r.batch_id "
                        + "JOIN JSON_TABLE(b.mapping_json,'$.fields[*]' COLUMNS ("
                        + "field_key VARCHAR(64) PATH '$.key',header_name VARCHAR(120) PATH '$.header')) f "
                        + "ON BINARY f.header_name=JSON_UNQUOTE(JSON_EXTRACT(b.mapping_json,'$.recordColumn')) "
                        + "WHERE r.organization_id=? AND r.card_id=? AND b.source_key=? AND b.status='confirmed' "
                        + "AND r.detail_key IS NOT NULL AND f.header_name<>''",
                organizationId, cardId, sourceKey)) {
            String key = s(row, "detailKey");
            identifiers.computeIfAbsent(key, ignored -> new LinkedHashMap<>()).put(s(row, "fieldKey"), key);
        }
        return identifiers;
    }

    private Map<String,Object> projectMembership(Actor actor, String customerId, String sourceKey,
                                                 Map<String,Object> membership, Set<String> read, LocalDate today) {
        List<CrmCatalog.Field> fields = catalog.fields(sourceKey);
        LocalDate start = LocalDate.parse(s(membership, "startDate")), end = LocalDate.parse(s(membership, "endDate"));
        Map<String,Object> values = new LinkedHashMap<>();
        values.put("membership_type", s(membership, "membershipType"));
        values.put("start_date", s(membership, "startDate"));
        values.put("end_date", s(membership, "endDate"));
        values.put("membership_status", today.isBefore(start) ? "not_started" : today.isAfter(end) ? "expired" : "active");
        Map<String,Object> projected = filter(values, fields, read);
        List<Map<String,Object>> benefits = new ArrayList<>();
        for (var benefit : db.list("SELECT * FROM membership_benefits WHERE organization_id=? AND membership_id=? "
                + "AND deleted_at IS NULL ORDER BY created_at,id", actor.organizationId(), s(membership, "id"))) {
            Map<String,Object> benefitValues = new LinkedHashMap<>();
            benefitValues.put("benefit_name", s(benefit, "name"));
            benefitValues.put("fulfillment_mode", s(benefit, "fulfillmentMode"));
            benefitValues.put("quota_total", benefit.get("quotaTotal") == null ? null : n(benefit, "quotaTotal"));
            benefitValues.put("used_count", n(benefit, "usedCount"));
            benefitValues.put("remaining", benefit.get("quotaTotal") == null ? null
                    : n(benefit, "quotaTotal") - n(benefit, "usedCount"));
            benefitValues.put("completed_on", s(benefit, "completedOn"));
            Map<String,Object> benefitProjection = filter(benefitValues, fields, read);
            List<Map<String,Object>> fulfillments = new ArrayList<>();
            for (var fulfillment : db.list("SELECT * FROM benefit_fulfillments WHERE organization_id=? AND benefit_id=? "
                    + "ORDER BY occurred_on,created_at", actor.organizationId(), s(benefit, "id"))) {
                Map<String,Object> fulfillmentValues = new LinkedHashMap<>();
                fulfillmentValues.put("fulfillment_occurred_on", s(fulfillment, "occurredOn"));
                fulfillmentValues.put("fulfillment_amount", n(fulfillment, "amount"));
                fulfillmentValues.put("fulfillment_action", s(fulfillment, "action"));
                Map<String,Object> fulfillmentProjection = filter(fulfillmentValues, fields, read);
                if (fulfillmentProjection.isEmpty()) continue;
                Map<String,Object> item = new LinkedHashMap<>();
                item.put("id", s(fulfillment, "id"));
                item.put("fields", fulfillmentProjection);
                fulfillments.add(item);
            }
            if (read != null && benefitProjection.isEmpty() && fulfillments.isEmpty()) continue;
            Map<String,Object> item = new LinkedHashMap<>();
            item.put("id", s(benefit, "id"));
            item.put("rowVersion", n(benefit, "rowVersion"));
            item.put("fields", benefitProjection);
            item.put("fulfillments", fulfillments);
            benefits.add(item);
        }
        if (projected.isEmpty() && benefits.isEmpty()) return null;
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("id", s(membership, "id"));
        result.put("rowVersion", n(membership, "rowVersion"));
        result.put("fields", projected);
        result.put("benefits", benefits);
        return result;
    }

    private Map<String,Object> projectJson(Map<String,Object> data, List<CrmCatalog.Field> fields,
                                           String section, Set<String> read) {
        Map<String,Object> result = new LinkedHashMap<>();
        for (var field : fields) {
            if (!section.equals(field.section())) continue;
            if (!readable(read, field.key())) continue;
            if (data.containsKey(field.key())) result.put(field.key(), data.get(field.key()));
        }
        return result;
    }

    private Map<String,Object> filter(Map<String,Object> values, List<CrmCatalog.Field> fields, Set<String> read) {
        Map<String,Object> result = new LinkedHashMap<>();
        for (var field : fields) {
            if (!readable(read, field.key())) continue;
            if (values.containsKey(field.key())) result.put(field.key(), values.get(field.key()));
        }
        return result;
    }

    private boolean summaryReadable(Set<String> read, List<CrmCatalog.Field> fields) {
        if (read == null) return true;
        return fields.stream().anyMatch(field -> "summary".equals(field.section()) && read.contains(field.key()));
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

    private Map<String,Object> detailResult(Actor actor, String customerId, CrmCatalog.Source source,
                                            Map<String,Object> detail) {
        return Map.of("id", s(detail, "id"), "rowVersion", n(detail, "rowVersion"), "updated", true);
    }

    private Map<String,Object> membershipResult(Actor actor, String customerId, String sourceKey, String membershipId) {
        var row = db.find("SELECT row_version FROM customer_memberships WHERE organization_id=? AND id=?",
                actor.organizationId(), membershipId);
        return Map.of("id", membershipId, "customerId", customerId, "sourceKey", sourceKey,
                "rowVersion", n(row, "rowVersion"));
    }

    private Map<String,Object> benefitResult(Actor actor, String customerId, String sourceKey, String benefitId) {
        var row = db.find("SELECT row_version FROM membership_benefits WHERE organization_id=? AND id=?",
                actor.organizationId(), benefitId);
        return Map.of("id", benefitId, "rowVersion", n(row, "rowVersion"), "updated", true);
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

    // ---- Row helpers.

    private Map<String,Object> contactRow(String organizationId, String contactId) {
        return db.find("SELECT * FROM customer_contacts WHERE organization_id=? AND id=?", organizationId, contactId);
    }

    private Map<String,Object> detailContext(String organizationId, String detailId) {
        return db.find("SELECT d.*,c.customer_id,c.source_key FROM customer_source_details d "
                + "JOIN customer_source_cards c ON c.organization_id=d.organization_id AND c.id=d.card_id "
                + "WHERE d.organization_id=? AND d.id=?", organizationId, detailId);
    }

    private Map<String,Object> benefitContext(String organizationId, String benefitId) {
        return db.find("SELECT b.*,m.customer_id,m.source_key,m.deleted_at AS membership_deleted_at "
                + "FROM membership_benefits b JOIN customer_memberships m ON m.organization_id=b.organization_id "
                + "AND m.id=b.membership_id WHERE b.organization_id=? AND b.id=?", organizationId, benefitId);
    }

    private Map<String,CrmCatalog.Field> detailDefinitions(String sourceKey) {
        Map<String,CrmCatalog.Field> result = new LinkedHashMap<>();
        for (var field : catalog.fields(sourceKey))
            if ("detail".equals(field.section())) result.put(field.key(), field);
        return result;
    }

    /** Reject a write that targets an unknown/read-only field or a value of the wrong shape. */
    private Object normalize(CrmCatalog.Field field, Object raw) {
        if (raw == null) return null;
        String text = raw.toString().strip();
        if (text.isEmpty()) return null;
        if (text.length() > 4000) throw invalid("字段内容过长：" + field.header());
        try {
            return switch (field.type()) {
                case "integer" -> {
                    int value = raw instanceof Number number ? number.intValue() : Integer.parseInt(text);
                    yield value;
                }
                case "decimal" -> {
                    BigDecimal value = raw instanceof BigDecimal decimal ? decimal : new BigDecimal(text);
                    yield value.toPlainString();
                }
                case "date" -> LocalDate.parse(text).toString();
                case "datetime" -> {
                    try {
                        yield OffsetDateTime.parse(text).toInstant().toString();
                    } catch (DateTimeParseException ignored) {
                        yield LocalDateTime.parse(text).toString();
                    }
                }
                default -> text;
            };
        } catch (NumberFormatException | DateTimeParseException error) {
            throw invalid("字段格式不正确：" + field.header());
        }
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

    private LocalDate today(Actor actor) {
        return clock.instant().atZone(companyZone(actor)).toLocalDate();
    }

    private ZoneId companyZone(Actor actor) {
        String zone = s(db.one("SELECT time_zone FROM organizations WHERE id=?", actor.organizationId()), "timeZone");
        return ZoneId.of(zone);
    }

    private static Instant orderPlacement(Map<String,Object> detail, ZoneId zone) {
        if (!(detail.get("fields") instanceof Map<?,?> fields)
                || !(fields.get("ordered_at") instanceof String value)) return null;
        try {
            return OffsetDateTime.parse(value).toInstant();
        } catch (DateTimeParseException ignored) {
            try {
                return LocalDateTime.parse(value).atZone(zone).toInstant();
            } catch (DateTimeParseException invalid) {
                return null;
            }
        }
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

    private static String optional(Object value, int max, String label) {
        if (value == null) return null;
        String text = value.toString().strip();
        if (text.isEmpty()) return null;
        if (text.length() > max) throw invalid(label + "最多" + max + "字");
        return text;
    }

    private static LocalDate dateValue(Object value, String label) {
        if (value == null) throw invalid("请选择" + label);
        try {
            return LocalDate.parse(value.toString().strip());
        } catch (DateTimeParseException error) {
            throw invalid(label + "格式不正确");
        }
    }

    private static void allowed(Map<String,Object> input, Set<String> keys) {
        if (!keys.containsAll(input.keySet())) throw invalid("请求含不支持的字段");
    }

    private static ApiException invalid(String message) {
        return new ApiException(400, "INVALID_INPUT", message);
    }
}
