package cn.pandora.hr;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import cn.pandora.common.Writes;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.security.MessageDigest;
import java.sql.Date;
import java.time.Clock;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.*;

import static cn.pandora.common.Db.n;
import static cn.pandora.common.Db.s;

@Service
public class HrService {
    private static final int MAX_PDF_BYTES = 10 * 1024 * 1024;
    private final Db db;
    private final HrAccessService access;
    private final Clock clock;
    private final int defaultWarningDays;

    public HrService(Db db, HrAccessService access, Clock clock,
                     @Value("${pandora.hr.expiry-warning-days:30}") int defaultWarningDays) {
        this.db = db;
        this.access = access;
        this.clock = clock;
        this.defaultWarningDays = Math.max(1, Math.min(defaultWarningDays, 365));
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> directory(Actor actor, Map<String,String> filters) {
        access.require(actor);
        String query = trim(filters.get("q"), 200, "搜索内容");
        String department = trim(filters.get("departmentId"), 36, "部门");
        Boolean active = bool(filters.get("active"), "在职状态");
        int limit = limit(filters.get("limit")), offset = offset(filters.get("offset"));
        StringBuilder where = new StringBuilder(" WHERE u.organization_id=?");
        List<Object> args = new ArrayList<>(); args.add(actor.organizationId());
        if (query != null) {
            String needle = "%" + query.toLowerCase(Locale.ROOT) + "%";
            where.append(" AND (LOWER(u.display_name) LIKE ? OR LOWER(COALESCE(d.name,'')) LIKE ? OR LOWER(COALESCE(t.name,'')) LIKE ?)");
            args.add(needle); args.add(needle); args.add(needle);
        }
        if (department != null) { where.append(" AND ep.department_id=?"); args.add(department); }
        if (active != null) { where.append(" AND u.active=?"); args.add(active); }
        String base = " FROM users u JOIN principals pr ON pr.organization_id=u.organization_id AND pr.id=u.id "
                + "AND pr.account_type='employee' LEFT JOIN employee_placements ep ON ep.organization_id=u.organization_id "
                + "AND ep.employee_id=u.id LEFT JOIN departments d ON d.organization_id=ep.organization_id AND d.id=ep.department_id "
                + "LEFT JOIN teams t ON t.organization_id=ep.organization_id AND t.id=ep.team_id "
                + "LEFT JOIN positions p ON p.organization_id=ep.organization_id AND p.id=ep.position_id";
        long total = n(db.one("SELECT COUNT(*) AS c" + base + where, args.toArray()), "c");
        var pageArgs = new ArrayList<>(args); pageArgs.add(limit); pageArgs.add(offset);
        var items = db.list("SELECT u.id,u.display_name,u.active,u.hire_date,ep.department_id,ep.team_id,ep.position_id,"
                + "d.name AS department_name,t.name AS team_name,p.name AS position_name,COALESCE(h.row_version,0) AS profile_row_version"
                + base + " LEFT JOIN hr_employee_profiles h ON h.organization_id=u.organization_id AND h.employee_id=u.id"
                + where + " ORDER BY u.active DESC,u.display_name,u.id LIMIT ? OFFSET ?", pageArgs.toArray());
        var departments = db.list("SELECT d.id,d.name FROM departments d WHERE d.organization_id=? ORDER BY d.name,d.id",
                actor.organizationId());
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("items", items); result.put("total", total); result.put("departments", departments);
        result.put("limit", limit); result.put("offset", offset);
        result.put("nextOffset", offset + items.size() < total ? offset + items.size() : null);
        return result;
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> employee(Actor actor, String id) {
        access.require(actor);
        Map<String,Object> result = employeeRow(actor.organizationId(), id);
        var profile = db.find("SELECT duties,row_version FROM hr_employee_profiles WHERE organization_id=? AND employee_id=?",
                actor.organizationId(), id);
        result.put("duties", profile == null ? null : profile.get("duties"));
        result.put("profileRowVersion", profile == null ? 0 : n(profile, "rowVersion"));
        return result;
    }

    public void requireEmployee(Actor actor, String employeeId) {
        access.require(actor);
        employeeRow(actor.organizationId(), employeeId);
    }

    public Map<String,Object> updateEmployee(Actor actor, String id, String match, Map<String,Object> input) {
        access.require(actor);
        allowed(input, Set.of("duties"));
        if (!input.containsKey("duties")) throw invalid("请提供工作职责说明");
        if (!(input.get("duties") == null || input.get("duties") instanceof String))
            throw invalid("工作职责说明格式不正确");
        String duties = optionalText(input.get("duties"), "工作职责说明", 4000);
        employeeRow(actor.organizationId(), id);
        var profile = db.find("SELECT row_version FROM hr_employee_profiles WHERE organization_id=? AND employee_id=?",
                actor.organizationId(), id);
        long version = profile == null ? 0 : n(profile, "rowVersion");
        Writes.checkVersion(match, version);
        if (profile == null) {
            db.update("INSERT INTO hr_employee_profiles(organization_id,employee_id,duties) VALUES(?,?,?)",
                    actor.organizationId(), id, duties);
        } else {
            db.update("UPDATE hr_employee_profiles SET duties=?,row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) "
                    + "WHERE organization_id=? AND employee_id=?", duties, actor.organizationId(), id);
        }
        audit(actor, id, null, "hr.profile.updated", Map.of("dutiesChanged", true));
        return employee(actor, id);
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> contracts(Actor actor, String employeeId) {
        access.require(actor);
        employeeRow(actor.organizationId(), employeeId);
        var items = contractRows(actor.organizationId(), employeeId);
        return Map.of("items", items);
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> contract(Actor actor, String id) {
        access.require(actor);
        return contractRow(actor.organizationId(), id);
    }

    public void requireContract(Actor actor, String contractId) {
        access.require(actor);
        contractRow(actor.organizationId(), contractId);
    }

    public Map<String,Object> createContract(Actor actor, String employeeId, Map<String,Object> input) {
        access.require(actor);
        allowed(input, Set.of("contractCode","startDate","endDate","renewalOfContractId"));
        employeeRow(actor.organizationId(), employeeId);
        String code = requiredText(input.get("contractCode"), "合同标识", 100);
        LocalDate start = dateValue(input.get("startDate"), "开始日期");
        LocalDate end = input.get("endDate") == null ? null : dateValue(input.get("endDate"), "截止日期");
        if (end != null && end.isBefore(start)) throw invalid("截止日期不能早于开始日期");
        String renewal = optionalId(input.get("renewalOfContractId"), "续签关系");
        if (renewal != null) {
            var previous = contractRow(actor.organizationId(), renewal);
            if (!employeeId.equals(s(previous, "employeeId"))) throw invalid("续签只能引用同一员工的合同");
        }
        String id = Db.id();
        db.update("INSERT INTO hr_contracts(id,organization_id,employee_id,contract_code,start_date,end_date,"
                        + "renewal_of_contract_id,created_by) VALUES(?,?,?,?,?,?,?,?)",
                id, actor.organizationId(), employeeId, code, Date.valueOf(start),
                end == null ? null : Date.valueOf(end), renewal, actor.id());
        audit(actor, employeeId, id, "hr.contract.created", Map.of("contractCode", code, "startDate", start.toString(),
                "endDate", end == null ? "" : end.toString(), "renewalOfContractId", Objects.toString(renewal, "")));
        return contract(actor, id);
    }

    public Map<String,Object> updateContract(Actor actor, String id, String match, Map<String,Object> input) {
        access.require(actor);
        allowed(input, Set.of("contractCode","startDate","endDate","renewalOfContractId"));
        var current = db.one("SELECT * FROM hr_contracts WHERE organization_id=? AND id=?", actor.organizationId(), id);
        Writes.checkVersion(match, n(current, "rowVersion"));
        String employeeId = s(current, "employeeId");
        String code = input.containsKey("contractCode") ? requiredText(input.get("contractCode"), "合同标识", 100) : s(current, "contractCode");
        LocalDate start = input.containsKey("startDate") ? dateValue(input.get("startDate"), "开始日期") : LocalDate.parse(s(current, "startDate"));
        LocalDate end = input.containsKey("endDate")
                ? (input.get("endDate") == null ? null : dateValue(input.get("endDate"), "截止日期"))
                : (current.get("endDate") == null ? null : LocalDate.parse(s(current, "endDate")));
        if (end != null && end.isBefore(start)) throw invalid("截止日期不能早于开始日期");
        String renewal = input.containsKey("renewalOfContractId")
                ? optionalId(input.get("renewalOfContractId"), "续签关系") : s(current, "renewalOfContractId");
        if (renewal != null) {
            if (renewal.equals(id)) throw invalid("合同不能引用自身续签");
            var previous = contractRow(actor.organizationId(), renewal);
            if (!employeeId.equals(s(previous, "employeeId"))) throw invalid("续签只能引用同一员工的合同");
            if (references(actor.organizationId(), renewal, id, new HashSet<>()))
                throw invalid("续签关系不能形成循环");
        }
        db.update("UPDATE hr_contracts SET contract_code=?,start_date=?,end_date=?,renewal_of_contract_id=?,"
                        + "row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                code, Date.valueOf(start), end == null ? null : Date.valueOf(end), renewal, actor.organizationId(), id);
        audit(actor, employeeId, id, "hr.contract.updated", Map.of("contractCode", code));
        return contract(actor, id);
    }

    public Map<String,Object> addAttachment(Actor actor, String contractId, String match, MultipartFile file) {
        access.require(actor);
        var contract = db.one("SELECT * FROM hr_contracts WHERE organization_id=? AND id=? FOR UPDATE",
                actor.organizationId(), contractId);
        Writes.checkVersion(match, n(contract, "rowVersion"));
        if (file == null || file.isEmpty()) throw invalid("请选择PDF文件");
        if (file.getSize() <= 0 || file.getSize() > MAX_PDF_BYTES) throw invalid("合同附件须为10 MiB以内的PDF");
        byte[] content;
        try { content = file.getBytes(); }
        catch (IOException error) { throw invalid("无法读取上传文件"); }
        if (content.length < 5 || content[0] != '%' || content[1] != 'P' || content[2] != 'D' || content[3] != 'F' || content[4] != '-')
            throw invalid("合同附件必须是真正的PDF文件");
        String original = Objects.toString(file.getOriginalFilename(), "").replace('\\', '/');
        original = original.substring(original.lastIndexOf('/') + 1).strip();
        if (original.isBlank() || original.length() > 255) throw invalid("文件名无效");
        String sha = sha256(content);
        String attachmentId = Db.id();
        db.update("INSERT INTO hr_contract_attachments(id,organization_id,contract_id,employee_id,file_name,content_type,"
                        + "byte_size,sha256,content,created_by) VALUES(?,?,?,?,?,'application/pdf',?,?,?,?)",
                attachmentId, actor.organizationId(), contractId, s(contract, "employeeId"), original,
                content.length, sha, content, actor.id());
        db.update("UPDATE hr_contracts SET row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                actor.organizationId(), contractId);
        audit(actor, s(contract, "employeeId"), contractId, "hr.contract.attachment_added",
                Map.of("attachmentId", attachmentId, "fileName", original, "byteSize", content.length, "sha256", sha));
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("contractId", contractId);
        result.put("attachmentId", attachmentId);
        result.put("fileName", original);
        result.put("byteSize", content.length);
        result.put("rowVersion", n(db.one("SELECT row_version FROM hr_contracts WHERE organization_id=? AND id=?",
                actor.organizationId(), contractId), "rowVersion"));
        return result;
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> download(Actor actor, String attachmentId) {
        access.require(actor);
        var attachment = db.find("SELECT a.id,a.file_name,a.content_type,a.byte_size,a.contract_id,a.employee_id,"
                + "c.contract_code FROM hr_contract_attachments a JOIN hr_contracts c ON c.organization_id=a.organization_id "
                + "AND c.id=a.contract_id WHERE a.organization_id=? AND a.id=?", actor.organizationId(), attachmentId);
        if (attachment == null) throw new ApiException(404, "NOT_FOUND", "合同附件不存在");
        byte[] content = db.jdbc.queryForObject("SELECT content FROM hr_contract_attachments WHERE organization_id=? AND id=?",
                byte[].class, actor.organizationId(), attachmentId);
        if (content == null) throw new ApiException(404, "NOT_FOUND", "合同附件不存在");
        attachment.put("content", content);
        return attachment;
    }

    @Transactional(readOnly=true, isolation=Isolation.REPEATABLE_READ)
    public Map<String,Object> expiring(Actor actor, Map<String,String> filters) {
        access.require(actor);
        int days = intValue(filters.get("days"), defaultWarningDays, 0, 365, "预警天数");
        int limit = limit(filters.get("limit")), offset = offset(filters.get("offset"));
        LocalDate today = today(actor);
        LocalDate cutoff = today.plusDays(days);
        var rows = db.list("SELECT c.id,c.employee_id,c.contract_code,c.start_date,c.end_date,c.renewal_of_contract_id,"
                + "c.row_version,u.display_name,d.name AS department_name,t.name AS team_name FROM hr_contracts c "
                + "JOIN users u ON u.organization_id=c.organization_id AND u.id=c.employee_id "
                + "LEFT JOIN employee_placements ep ON ep.organization_id=u.organization_id AND ep.employee_id=u.id "
                + "LEFT JOIN departments d ON d.organization_id=ep.organization_id AND d.id=ep.department_id "
                + "LEFT JOIN teams t ON t.organization_id=ep.organization_id AND t.id=ep.team_id "
                + "WHERE c.organization_id=? AND u.active=1 AND c.end_date IS NOT NULL AND c.start_date<=? AND c.end_date<=? "
                + "ORDER BY c.end_date,c.id", actor.organizationId(), Date.valueOf(today), Date.valueOf(cutoff));
        List<Map<String,Object>> eligible = new ArrayList<>();
        for (var row : rows) {
            if (coveredByLaterContract(actor.organizationId(), s(row, "id"), s(row, "employeeId"),
                    LocalDate.parse(s(row, "endDate")))) continue;
            Map<String,Object> item = new LinkedHashMap<>(row);
            LocalDate end = LocalDate.parse(s(row, "endDate"));
            long left = ChronoUnit.DAYS.between(today, end);
            item.put("daysLeft", left);
            item.put("expiryStatus", left < 0 ? "expired" : "expiring");
            eligible.add(item);
        }
        long total = eligible.size();
        int from = Math.min(offset, eligible.size()), to = Math.min(from + limit, eligible.size());
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("items", eligible.subList(from, to)); result.put("total", total);
        result.put("warningDays", days); result.put("limit", limit); result.put("offset", offset);
        result.put("nextOffset", to < total ? to : null);
        return result;
    }

    private boolean coveredByLaterContract(String organizationId, String contractId, String employeeId,
                                           LocalDate end) {
        var later = db.find("SELECT id FROM hr_contracts WHERE organization_id=? AND employee_id=? "
                + "AND renewal_of_contract_id=? AND start_date<=? ORDER BY start_date LIMIT 1",
                organizationId, employeeId, contractId, Date.valueOf(end.plusDays(1)));
        return later != null;
    }

    private boolean references(String organizationId, String contractId, String target, Set<String> seen) {
        if (contractId == null || !seen.add(contractId)) return false;
        if (contractId.equals(target)) return true;
        var row = db.find("SELECT renewal_of_contract_id FROM hr_contracts WHERE organization_id=? AND id=?",
                organizationId, contractId);
        return row != null && references(organizationId, s(row, "renewalOfContractId"), target, seen);
    }

    private Map<String,Object> employeeRow(String organizationId, String id) {
        var row = db.find("SELECT u.id,u.display_name,u.active,u.hire_date,ep.department_id,ep.team_id,ep.position_id,"
                + "d.name AS department_name,t.name AS team_name,p.name AS position_name FROM users u "
                + "JOIN principals pr ON pr.organization_id=u.organization_id AND pr.id=u.id AND pr.account_type='employee' "
                + "LEFT JOIN employee_placements ep ON ep.organization_id=u.organization_id AND ep.employee_id=u.id "
                + "LEFT JOIN departments d ON d.organization_id=ep.organization_id AND d.id=ep.department_id "
                + "LEFT JOIN teams t ON t.organization_id=ep.organization_id AND t.id=ep.team_id "
                + "LEFT JOIN positions p ON p.organization_id=ep.organization_id AND p.id=ep.position_id "
                + "WHERE u.organization_id=? AND u.id=?", organizationId, id);
        if (row == null) throw new ApiException(404, "EMPLOYEE_NOT_FOUND", "员工不存在");
        return new LinkedHashMap<>(row);
    }

    private Map<String,Object> contractRow(String organizationId, String id) {
        var row = db.find("SELECT c.id,c.employee_id,c.contract_code,c.start_date,c.end_date,c.renewal_of_contract_id,"
                + "c.row_version,c.created_at,c.updated_at,u.display_name FROM hr_contracts c JOIN users u "
                + "ON u.organization_id=c.organization_id AND u.id=c.employee_id WHERE c.organization_id=? AND c.id=?",
                organizationId, id);
        if (row == null) throw new ApiException(404, "NOT_FOUND", "合同不存在");
        Map<String,Object> result = new LinkedHashMap<>(row);
        result.put("attachments", db.list("SELECT id,file_name,content_type,byte_size,sha256,created_at "
                + "FROM hr_contract_attachments WHERE organization_id=? AND contract_id=? ORDER BY created_at,id",
                organizationId, id));
        return result;
    }

    private List<Map<String,Object>> contractRows(String organizationId, String employeeId) {
        List<Map<String,Object>> result = new ArrayList<>();
        for (var row : db.list("SELECT id,employee_id,contract_code,start_date,end_date,renewal_of_contract_id,row_version,"
                + "created_at,updated_at FROM hr_contracts WHERE organization_id=? AND employee_id=? ORDER BY start_date,id",
                organizationId, employeeId)) {
            Map<String,Object> item = new LinkedHashMap<>(row);
            item.put("attachments", db.list("SELECT id,file_name,content_type,byte_size,sha256,created_at "
                    + "FROM hr_contract_attachments WHERE organization_id=? AND contract_id=? ORDER BY created_at,id",
                    organizationId, s(row, "id")));
            result.add(item);
        }
        return result;
    }

    private void audit(Actor actor, String employeeId, String contractId, String action, Map<String,Object> details) {
        db.update("INSERT INTO hr_audit(id,organization_id,employee_id,contract_id,action,actor_id,details_json) VALUES(?,?,?,?,?,?,?)",
                Db.id(), actor.organizationId(), employeeId, contractId, action, actor.id(), db.json(details));
    }

    private LocalDate today(Actor actor) {
        String zone = s(db.one("SELECT time_zone FROM organizations WHERE id=?", actor.organizationId()), "timeZone");
        return clock.instant().atZone(ZoneId.of(zone)).toLocalDate();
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

    private static String optionalId(Object value, String label) {
        if (value == null) return null;
        String text = value.toString().strip();
        if (text.isEmpty()) return null;
        if (text.length() > 36) throw invalid(label + "无效");
        return text;
    }

    private static LocalDate dateValue(Object value, String label) {
        String text = requiredText(value, label, 10);
        try { return LocalDate.parse(text); }
        catch (RuntimeException error) { throw invalid(label + "格式不正确"); }
    }

    private static Boolean bool(String value, String label) {
        if (value == null || value.isBlank()) return null;
        if ("true".equals(value)) return true;
        if ("false".equals(value)) return false;
        throw invalid(label + "筛选无效");
    }

    private static int limit(String raw) {
        return intValue(raw, 50, 1, 100, "分页大小");
    }

    private static int offset(String raw) {
        return intValue(raw, 0, 0, Integer.MAX_VALUE, "分页位置");
    }

    private static int intValue(String raw, int defaultValue, int min, int max, String label) {
        if (raw == null || raw.isBlank()) return defaultValue;
        try {
            int value = Integer.parseInt(raw);
            if (value < min || value > max) throw new NumberFormatException();
            return value;
        } catch (NumberFormatException error) { throw invalid(label + "无效"); }
    }

    private static String sha256(byte[] content) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(content));
        } catch (Exception error) {
            throw new IllegalStateException("无法计算附件摘要", error);
        }
    }

    private static ApiException invalid(String message) {
        return new ApiException(400, "INVALID_INPUT", message);
    }
}
