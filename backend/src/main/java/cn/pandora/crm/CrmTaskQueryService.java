package cn.pandora.crm;

import cn.pandora.auth.Access;
import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;

import java.time.Clock;
import java.time.Instant;
import java.util.*;

import static cn.pandora.common.Db.s;

/**
 * Customer-side published task queries and the follow-up report. A task is visible here only when the
 * caller can read the task itself and separately holds the customer name + task-link read grant. The
 * report permission never widens either range.
 */
@Service
public class CrmTaskQueryService {
    private final Db db;
    private final Access access;
    private final CrmPermissions permissions;
    private final Clock clock;

    public CrmTaskQueryService(Db db, Access access, CrmPermissions permissions, Clock clock) {
        this.db = db;
        this.access = access;
        this.permissions = permissions;
        this.clock = clock;
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> customerTasks(Actor actor, String customerId, Map<String,String> filters) {
        permissions.requireCustomerTaskRead(actor, customerId);
        access.requireCurrent(actor);
        String status = filters.getOrDefault("status", "all");
        if (!Set.of("open", "done", "all", "overdue").contains(status)) throw invalid("客户任务筛选无效");
        int limit = limit(filters.get("limit")), offset = offset(filters.get("offset"));
        List<Map<String,Object>> rows = linkedTasks(actor, customerId, null, "overdue".equals(status), true);
        if ("open".equals(status)) rows = rows.stream().filter(row -> !Boolean.TRUE.equals(row.get("done"))).toList();
        if ("done".equals(status)) rows = rows.stream().filter(row -> Boolean.TRUE.equals(row.get("done"))).toList();
        rows = rows.stream().map(this::taskItem).toList();
        long total = rows.size();
        int from = Math.min(offset, rows.size());
        int to = Math.min(from + limit, rows.size());
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("items", new ArrayList<>(rows.subList(from, to)));
        result.put("total", total);
        result.put("limit", limit);
        result.put("offset", offset);
        result.put("nextOffset", to < rows.size() ? (long) to : null);
        result.put("status", status);
        return result;
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> customerTask(Actor actor, String customerId, String taskId) {
        permissions.requireCustomerTaskRead(actor, customerId);
        access.requireCurrent(actor);
        for (var row : linkedTasks(actor, customerId, null, false, true, taskId)) {
            var item = taskItem(row);
            item.remove("assigneeIds");
            item.put("description", row.get("description"));
            item.put("assigneeNames", db.list("SELECT u.display_name FROM task_version_assignees a "
                            + "JOIN users u ON u.organization_id=a.organization_id AND u.id=a.user_id "
                            + "WHERE a.organization_id=? AND a.version_id=? ORDER BY a.ordinal,a.user_id",
                    actor.organizationId(), row.get("versionId")).stream()
                    .map(value -> s(value, "displayName")).toList());
            return item;
        }
        throw new ApiException(404, "TASK_NOT_FOUND", "客户任务不存在或无权查看");
    }

    /** Used by the customer detail projection; one short preview without ordinary task visibility. */
    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> customerTaskView(Actor actor, String customerId, int max) {
        Map<String,Object> result = new LinkedHashMap<>();
        boolean readable = permissions.canSeeCustomerTask(actor, customerId);
        result.put("readable", readable);
        if (!readable) {
            result.put("items", List.of());
            result.put("open", 0L);
            result.put("done", 0L);
            result.put("overdue", 0L);
            return result;
        }
        List<Map<String,Object>> rows = linkedTasks(actor, customerId, null, false, true).stream()
                .map(this::taskItem).toList();
        result.put("items", rows.stream().limit(Math.max(1, Math.min(200, max))).toList());
        result.put("open", rows.stream().filter(row -> !Boolean.TRUE.equals(row.get("done"))).count());
        result.put("done", rows.stream().filter(row -> Boolean.TRUE.equals(row.get("done"))).count());
        result.put("overdue", rows.stream().filter(row -> Boolean.TRUE.equals(row.get("overdue"))).count());
        return result;
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> followUpReport(Actor actor, Map<String,String> filters) {
        permissions.requireReport(actor);
        access.requireCurrent(actor);
        String employeeId = filters.get("employeeId");
        if (employeeId != null && !employeeId.isBlank()) {
            employeeId = employeeId.strip();
            if (db.find("SELECT u.id FROM users u JOIN principals p ON p.organization_id=u.organization_id "
                            + "AND p.id=u.id AND p.account_type='employee' WHERE u.organization_id=? AND u.id=?",
                    actor.organizationId(), employeeId) == null) throw new ApiException(404, "EMPLOYEE_NOT_FOUND", "员工不存在");
        } else employeeId = null;
        String overdueRaw = filters.get("overdue");
        if (overdueRaw != null && !overdueRaw.isBlank() && !Set.of("true", "false").contains(overdueRaw))
            throw invalid("逾期筛选只能为 true 或 false");
        boolean overdueOnly = "true".equals(overdueRaw);
        int limit = limit(filters.get("limit")), offset = offset(filters.get("offset"));
        List<Map<String,Object>> rows = linkedTasks(actor, null, employeeId, overdueOnly).stream()
                .filter(row -> !Boolean.TRUE.equals(row.get("done")))
                .map(this::taskItem).toList();
        long tasks = rows.size();
        long overdueTasks = rows.stream().filter(row -> Boolean.TRUE.equals(row.get("overdue"))).count();
        Map<String,Map<String,Object>> customers = new LinkedHashMap<>();
        for (var row : rows) {
            String customerId = s(row, "customerId");
            Map<String,Object> item = customers.computeIfAbsent(customerId, key -> {
                Map<String,Object> value = new LinkedHashMap<>();
                value.put("customerId", key);
                value.put("customerName", s(row, "customerName"));
                value.put("taskCount", 0L);
                value.put("overdueCount", 0L);
                return value;
            });
            item.put("taskCount", (Long) item.get("taskCount") + 1L);
            if (Boolean.TRUE.equals(row.get("overdue")))
                item.put("overdueCount", (Long) item.get("overdueCount") + 1L);
        }
        List<Map<String,Object>> customerRows = new ArrayList<>(customers.values());
        customerRows.sort(Comparator.comparing((Map<String,Object> row) -> s(row, "customerName"))
                .thenComparing(row -> s(row, "customerId")));
        int from = Math.min(offset, rows.size());
        int to = Math.min(from + limit, rows.size());
        Map<String,Object> totals = new LinkedHashMap<>();
        totals.put("customers", (long) customers.size());
        totals.put("tasks", tasks);
        totals.put("overdueTasks", overdueTasks);
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("filters", Map.of("employeeId", employeeId == null ? "" : employeeId, "overdue", overdueOnly));
        result.put("totals", totals);
        result.put("customers", customerRows);
        result.put("tasks", new ArrayList<>(rows.subList(from, to)));
        result.put("limit", limit);
        result.put("offset", offset);
        result.put("nextOffset", to < rows.size() ? (long) to : null);
        return result;
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> reportAssignees(Actor actor) {
        permissions.requireReport(actor);
        access.requireCurrent(actor);
        Set<String> ids = new TreeSet<>();
        for (var task : linkedTasks(actor, null, null, false)) {
            Object raw = task.get("assigneeIds");
            if (raw instanceof Collection<?> assignees)
                for (Object id : assignees) if (id != null) ids.add(String.valueOf(id));
        }
        List<Map<String,Object>> items = new ArrayList<>();
        for (String id : ids) {
            var row = db.find("SELECT id,display_name FROM users WHERE organization_id=? AND id=?",
                    actor.organizationId(), id);
            if (row != null) items.add(Map.of("id", id, "name", s(row, "displayName")));
        }
        items.sort(Comparator.comparing(item -> s(item, "name")));
        return Map.of("items", items);
    }

    /**
     * One row per current published task linked to a customer. A multi-owner task is filtered by any
     * owner but still appears once; a pending proposal is never read because only current_version_id
     * is joined.
     */
    private List<Map<String,Object>> linkedTasks(Actor actor, String customerId, String employeeId,
                                                 boolean overdueOnly) {
        return linkedTasks(actor, customerId, employeeId, overdueOnly, false);
    }

    private List<Map<String,Object>> linkedTasks(Actor actor, String customerId, String employeeId,
                                                 boolean overdueOnly, boolean crmTaskRead) {
        return linkedTasks(actor, customerId, employeeId, overdueOnly, crmTaskRead, null);
    }

    private List<Map<String,Object>> linkedTasks(Actor actor, String customerId, String employeeId,
                                                 boolean overdueOnly, boolean crmTaskRead, String taskId) {
        StringBuilder sql = new StringBuilder("SELECT t.*,v.id AS version_id,v.title,v.priority,v.all_day,"
                + (taskId == null ? "" : "v.description,")
                + "v.start_at,v.due_at,v.start_date,v.due_date,v.customer_id FROM tasks t "
                + "JOIN task_versions v ON v.organization_id=t.organization_id AND v.id=t.current_version_id "
                + "WHERE t.organization_id=? AND t.deleted_at IS NULL AND v.customer_id IS NOT NULL");
        List<Object> args = new ArrayList<>();
        args.add(actor.organizationId());
        if (customerId != null) { sql.append(" AND v.customer_id=?"); args.add(customerId); }
        if (taskId != null) { sql.append(" AND t.id=?"); args.add(taskId); }
        List<Map<String,Object>> result = new ArrayList<>();
        Instant now = clock.instant();
        for (var row : db.list(sql.toString(), args.toArray())) {
            String linkedCustomer = s(row, "customerId");
            if (!crmTaskRead && !permissions.canSeeTaskLink(actor, linkedCustomer)) continue;
            Map<String,Object> task = new LinkedHashMap<>();
            for (String key : List.of("id", "organizationId", "originalCreatorId", "currentVersionId",
                    "executionState", "deletedAt")) task.put(key, row.get(key));
            Map<String,Object> version = new LinkedHashMap<>();
            for (String key : List.of("id", "organizationId", "taskId", "title", "priority", "allDay",
                    "startAt", "dueAt", "startDate", "dueDate", "customerId")) version.put(key, row.get(key));
            List<String> owners = db.list("SELECT user_id FROM task_version_assignees WHERE organization_id=? "
                            + "AND version_id=? ORDER BY ordinal,user_id", actor.organizationId(), s(row, "versionId"))
                    .stream().map(value -> s(value, "userId")).toList();
            if (!crmTaskRead && !access.canSeeTask(actor, task, version, owners)) continue;
            if (employeeId != null && !owners.contains(employeeId)) continue;
            boolean done = "done".equals(s(row, "executionState"));
            boolean overdue = !done && s(row, "dueAt") != null && Instant.parse(s(row, "dueAt")).isBefore(now);
            if (overdueOnly && !overdue) continue;
            Map<String,Object> item = new LinkedHashMap<>();
            item.put("taskId", s(row, "id"));
            item.put("title", s(row, "title"));
            item.put("priority", s(row, "priority"));
            item.put("executionState", s(row, "executionState"));
            item.put("allDay", row.get("allDay"));
            item.put("startAt", row.get("startAt"));
            item.put("dueAt", row.get("dueAt"));
            item.put("startDate", row.get("startDate"));
            item.put("dueDate", row.get("dueDate"));
            item.put("assigneeIds", owners);
            if (taskId != null) {
                item.put("description", row.get("description"));
                item.put("versionId", s(row, "versionId"));
            }
            item.put("customerId", linkedCustomer);
            var customer = db.find("SELECT name FROM customers WHERE organization_id=? AND id=?",
                    actor.organizationId(), linkedCustomer);
            item.put("customerName", customer == null ? null : s(customer, "name"));
            item.put("done", done);
            item.put("overdue", overdue);
            result.add(item);
        }
        result.sort(Comparator.comparing((Map<String,Object> item) -> s(item, "dueAt") == null ? "~" : s(item, "dueAt"))
                .thenComparing(item -> s(item, "taskId")));
        return result;
    }

    private Map<String,Object> taskItem(Map<String,Object> row) {
        Map<String,Object> item = new LinkedHashMap<>();
        item.put("taskId", s(row, "taskId"));
        item.put("title", s(row, "title"));
        item.put("priority", s(row, "priority"));
        item.put("executionState", s(row, "executionState"));
        item.put("allDay", row.get("allDay"));
        item.put("startAt", row.get("startAt"));
        item.put("dueAt", row.get("dueAt"));
        item.put("startDate", row.get("startDate"));
        item.put("dueDate", row.get("dueDate"));
        item.put("assigneeIds", row.get("assigneeIds"));
        item.put("customerId", s(row, "customerId"));
        item.put("customerName", s(row, "customerName"));
        item.put("done", Boolean.TRUE.equals(row.get("done")));
        item.put("overdue", Boolean.TRUE.equals(row.get("overdue")));
        return item;
    }

    private static int limit(String raw) {
        if (raw == null || raw.isBlank()) return 50;
        try { return Math.max(1, Math.min(200, Integer.parseInt(raw.strip()))); }
        catch (NumberFormatException error) { throw invalid("分页大小无效"); }
    }

    private static int offset(String raw) {
        if (raw == null || raw.isBlank()) return 0;
        try { return Math.max(0, Integer.parseInt(raw.strip())); }
        catch (NumberFormatException error) { throw invalid("分页位置无效"); }
    }

    private static ApiException invalid(String message) {
        return new ApiException(400, "INVALID_INPUT", message);
    }
}
