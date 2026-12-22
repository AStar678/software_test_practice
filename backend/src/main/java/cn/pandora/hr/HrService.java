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
    private final Db db;
    private final HrAccessService access;
    private final HrContractPdfService pdf;
    private final Clock clock;
    private final int defaultWarningDays;

    public HrService(Db db, HrAccessService access, HrContractPdfService pdf, Clock clock,
                     @Value("${pandora.hr.expiry-warning-days:30}") int defaultWarningDays) {
        this.db = db;
        this.access = access;
        this.pdf = pdf;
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

    /** New contracts and renewals always carry a signed PDF and atomically create the term projection. */
    public Map<String,Object> createContractWithPdf(Actor actor, String employeeId, Map<String,Object> input,
                                                    MultipartFile file) {
        access.require(actor);
        return createContractInternal(actor, employeeId, input, file);
    }

    /** Internal transaction participant used by the onboarding command, which authorizes the actor itself. */
    public Map<String,Object> createContractForOnboarding(Actor actor, String employeeId, Map<String,Object> input,
                                                          MultipartFile file) {
        return createContractInternal(actor, employeeId, input, file);
    }

    private Map<String,Object> createContractInternal(Actor actor, String employeeId, Map<String,Object> input,
                                                      MultipartFile file) {
        Set<String> contractFields = new LinkedHashSet<>(Set.of(
                "contractCode", "startDate", "endDate", "renewalOfContractId", "signedConfirmed", "termType"));
        contractFields.addAll(HrContractPdfService.SUPPLEMENT_FIELDS);
        allowed(input, contractFields);
        employeeRow(actor.organizationId(), employeeId);
        if (!Boolean.TRUE.equals(input.get("signedConfirmed"))) throw invalid("请确认劳动合同已由双方签署");
        String code = requiredText(input.get("contractCode"), "合同标识", 100);
        LocalDate start = dateValue(input.get("startDate"), "开始日期");
        LocalDate end = input.get("endDate") == null ? null : dateValue(input.get("endDate"), "截止日期");
        if (end != null && end.isBefore(start)) throw invalid("截止日期不能早于开始日期");
        String renewal = optionalId(input.get("renewalOfContractId"), "续签关系");
        if (renewal != null) {
            var previous = contractRow(actor.organizationId(), renewal);
            if (!employeeId.equals(s(previous, "employeeId"))) throw invalid("续签只能引用同一员工的合同");
        }
        HrContractPdfService.Parsed parsed = pdf.parse(file);
        pdf.requireMatching(parsed, input);
        String id = Db.id();
        db.update("INSERT INTO hr_contracts(id,organization_id,employee_id,contract_code,start_date,end_date,"
                        + "renewal_of_contract_id,created_by) VALUES(?,?,?,?,?,?,?,?)",
                id, actor.organizationId(), employeeId, code, Date.valueOf(start),
                end == null ? null : Date.valueOf(end), renewal, actor.id());
        String attachmentId = insertAttachment(actor, id, employeeId, parsed, "signed_contract", null, null, null);
        db.update("INSERT INTO hr_contract_terms(organization_id,id,contract_id,employee_id,effective_date,end_date,open_ended) "
                        + "VALUES(?,?,?,?,?,?,?)", actor.organizationId(), Db.id(), id, employeeId,
                Date.valueOf(start), end == null ? null : Date.valueOf(end), end == null);
        insertSupplements(actor, id, employeeId, input, parsed);
        audit(actor, employeeId, id, "hr.contract.created", Map.of("contractCode", code,
                "startDate", start.toString(), "endDate", end == null ? "" : end.toString(),
                "renewalOfContractId", Objects.toString(renewal, ""),
                "attachmentId", attachmentId, "materialType", "signed_contract",
                "attachmentType", parsed.mediaType()));
        return contractRow(actor.organizationId(), id);
    }

    public Map<String,Object> correctContract(Actor actor, String id, String match, Map<String,Object> input) {
        access.require(actor);
        allowed(input, Set.of("reason","contractCode","startDate","endDate"));
        String reason = requiredText(input.get("reason"), "更正原因", 500);
        var current = db.one("SELECT * FROM hr_contracts WHERE organization_id=? AND id=? FOR UPDATE",
                actor.organizationId(), id);
        if (current == null) throw new ApiException(404, "NOT_FOUND", "合同不存在");
        Writes.checkVersion(match, n(current, "rowVersion"));
        String code = input.containsKey("contractCode") ? requiredText(input.get("contractCode"), "合同标识", 100)
                : s(current, "contractCode");
        LocalDate start = input.containsKey("startDate") ? dateValue(input.get("startDate"), "开始日期")
                : LocalDate.parse(s(current, "startDate"));
        LocalDate end = input.containsKey("endDate")
                ? (input.get("endDate") == null ? null : dateValue(input.get("endDate"), "截止日期"))
                : (current.get("endDate") == null ? null : LocalDate.parse(s(current, "endDate")));
        if (end != null && end.isBefore(start)) throw invalid("截止日期不能早于开始日期");
        String employeeId = s(current, "employeeId");
        Map<String,Object> before = Map.of("contractCode", s(current, "contractCode"),
                "startDate", s(current, "startDate"), "endDate", Objects.toString(current.get("endDate"), ""));
        Map<String,Object> after = new LinkedHashMap<>();
        after.put("contractCode", code); after.put("startDate", start.toString());
        after.put("endDate", end == null ? "" : end.toString());
        if (before.equals(after)) throw invalid("更正内容没有变化");
        db.update("UPDATE hr_contracts SET contract_code=?,start_date=?,end_date=?,row_version=row_version+1,"
                        + "updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                code, Date.valueOf(start), end == null ? null : Date.valueOf(end), actor.organizationId(), id);
        db.update("UPDATE hr_contract_terms SET effective_date=?,end_date=?,open_ended=?,row_version=row_version+1,"
                        + "updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND contract_id=? "
                        + "AND effective_date=(SELECT * FROM (SELECT MIN(effective_date) FROM hr_contract_terms "
                        + "WHERE organization_id=? AND contract_id=?) AS first_term)",
                Date.valueOf(start), end == null ? null : Date.valueOf(end), end == null,
                actor.organizationId(), id, actor.organizationId(), id);
        db.update("INSERT INTO hr_contract_events(organization_id,id,contract_id,employee_id,event_type,reason,"
                        + "before_json,after_json,created_by) VALUES(?,?,?,?,?,?,?,?,?)",
                actor.organizationId(), Db.id(), id, employeeId, "registration_correction", reason,
                db.json(before), db.json(after), actor.id());
        audit(actor, employeeId, id, "hr.contract.corrected", Map.of("reason", reason, "fields", input.keySet()));
        return contract(actor, id);
    }

    public Map<String,Object> addMaterial(Actor actor, String contractId, String match, Map<String,Object> input,
                                          MultipartFile file) {
        access.require(actor);
        allowed(input, Set.of("materialType","effectiveDate","reason","newEndDate","openEnded","replacesAttachmentId"));
        String type = requiredText(input.get("materialType"), "材料类型", 24);
        if (!Set.of("correction","amendment","termination").contains(type))
            throw invalid("材料类型无效");
        String reason = requiredText(input.get("reason"), "材料原因", 500);
        var contract = db.one("SELECT * FROM hr_contracts WHERE organization_id=? AND id=? FOR UPDATE",
                actor.organizationId(), contractId);
        if (contract == null) throw new ApiException(404, "NOT_FOUND", "合同不存在");
        Writes.checkVersion(match, n(contract, "rowVersion"));
        LocalDate effective = input.get("effectiveDate") == null ? null
                : dateValue(input.get("effectiveDate"), "生效日期");
        LocalDate newEnd = input.get("newEndDate") == null ? null
                : dateValue(input.get("newEndDate"), "新截止日期");
        boolean openEnded = Boolean.TRUE.equals(input.get("openEnded"));
        if (type.equals("amendment")) {
            if (effective == null) throw invalid("变更协议须填写生效日期");
            if (!openEnded && newEnd == null) throw invalid("固定期限变更须填写新截止日期");
            if (newEnd != null && newEnd.isBefore(effective)) throw invalid("新截止日期不能早于生效日期");
        }
        if (type.equals("termination") && effective == null) throw invalid("解除或终止须填写生效日期");
        String replaces = optionalId(input.get("replacesAttachmentId"), "被补正材料");
        if (replaces != null) {
            var old = db.find("SELECT id FROM hr_contract_attachments WHERE organization_id=? AND contract_id=? AND id=?",
                    actor.organizationId(), contractId, replaces);
            if (old == null) throw invalid("被补正材料不属于该合同");
        }
        HrContractPdfService.Parsed parsed = pdf.parse(file);
        String employeeId = s(contract, "employeeId");
        String attachmentId = insertAttachment(actor, contractId, employeeId, parsed, type, effective, reason, replaces);
        if (replaces != null) {
            db.update("UPDATE hr_contract_attachments SET superseded_by_attachment_id=? WHERE organization_id=? AND id=?",
                    attachmentId, actor.organizationId(), replaces);
        }
        db.update("INSERT INTO hr_contract_events(organization_id,id,contract_id,employee_id,event_type,reason,"
                        + "effective_date,after_json,attachment_id,created_by) VALUES(?,?,?,?,?,?,?,?,?,?)",
                actor.organizationId(), Db.id(), contractId, employeeId,
                type.equals("amendment") ? "term_amendment" : type.equals("termination") ? "termination"
                        : "attachment_correction",
                reason, effective == null ? null : Date.valueOf(effective),
                db.json(Map.of("newEndDate", newEnd == null ? "" : newEnd.toString(), "openEnded", openEnded)),
                attachmentId, actor.id());
        if (type.equals("amendment")) {
            int updated = db.update("UPDATE hr_contract_terms SET end_date=?,open_ended=?,termination_date=NULL,"
                            + "termination_reason=NULL,row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) "
                            + "WHERE organization_id=? AND contract_id=? AND effective_date=?",
                    newEnd == null ? null : Date.valueOf(newEnd), openEnded,
                    actor.organizationId(), contractId, Date.valueOf(effective));
            if (updated == 0) {
                db.update("INSERT INTO hr_contract_terms(organization_id,id,contract_id,employee_id,effective_date,"
                                + "end_date,open_ended) VALUES(?,?,?,?,?,?,?)",
                        actor.organizationId(), Db.id(), contractId, employeeId, Date.valueOf(effective),
                        newEnd == null ? null : Date.valueOf(newEnd), openEnded);
            }
        }
        db.update("UPDATE hr_contracts SET row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) "
                + "WHERE organization_id=? AND id=?", actor.organizationId(), contractId);
        if (type.equals("termination")) {
            int updated = db.update("UPDATE hr_contract_terms SET termination_date=?,termination_reason=?,"
                            + "row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) "
                            + "WHERE organization_id=? AND contract_id=? AND effective_date=?",
                    Date.valueOf(effective), reason, actor.organizationId(), contractId, Date.valueOf(effective));
            if (updated == 0) {
                db.update("INSERT INTO hr_contract_terms(organization_id,id,contract_id,employee_id,effective_date,"
                                + "end_date,open_ended,termination_date,termination_reason) "
                                + "SELECT ?,?,?,?,?,end_date,open_ended,?,? FROM hr_contract_terms "
                                + "WHERE organization_id=? AND contract_id=? ORDER BY effective_date DESC LIMIT 1",
                        actor.organizationId(), Db.id(), contractId, employeeId, Date.valueOf(effective),
                        Date.valueOf(effective), reason, actor.organizationId(), contractId);
            }
        }
        audit(actor, employeeId, contractId, "hr.contract.material_added",
                Map.of("materialType", type, "reason", reason, "attachmentId", attachmentId));
        return contract(actor, contractId);
    }

    private String insertAttachment(Actor actor, String contractId, String employeeId,
                                    HrContractPdfService.Parsed parsed, String materialType,
                                    LocalDate effectiveDate, String reason, String replacesAttachmentId) {
        String id = Db.id();
        db.update("INSERT INTO hr_contract_attachments(id,organization_id,contract_id,employee_id,file_name,content_type,"
                        + "material_type,effective_date,reason,replaces_attachment_id,byte_size,sha256,content,created_by) "
                        + "VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                id, actor.organizationId(), contractId, employeeId, parsed.fileName(), parsed.mediaType(), materialType,
                effectiveDate == null ? null : Date.valueOf(effectiveDate), reason, replacesAttachmentId,
                parsed.byteSize(), parsed.sha256(), parsed.content(), actor.id());
        return id;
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
        HrContractPdfService.Parsed parsed = pdf.parse(file);
        String attachmentId = Db.id();
        db.update("INSERT INTO hr_contract_attachments(id,organization_id,contract_id,employee_id,file_name,content_type,"
                        + "byte_size,sha256,content,created_by) VALUES(?,?,?,?,?,?,?,?,?,?)",
                attachmentId, actor.organizationId(), contractId, s(contract, "employeeId"), parsed.fileName(),
                parsed.mediaType(), parsed.byteSize(), parsed.sha256(), parsed.content(), actor.id());
        db.update("UPDATE hr_contracts SET row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                actor.organizationId(), contractId);
        audit(actor, s(contract, "employeeId"), contractId, "hr.contract.attachment_added",
                Map.of("attachmentId", attachmentId, "fileName", parsed.fileName(),
                        "byteSize", parsed.byteSize(), "sha256", parsed.sha256()));
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("contractId", contractId);
        result.put("attachmentId", attachmentId);
        result.put("fileName", parsed.fileName());
        result.put("byteSize", parsed.byteSize());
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
        var rows = ContractExpiry.eligible(db, actor.organizationId(), today, null, today.plusDays(days));
        List<Map<String,Object>> eligible = new ArrayList<>();
        for (var row : rows) {
            Map<String,Object> item = new LinkedHashMap<>(row);
            LocalDate end = LocalDate.parse(s(row, "effectiveEndDate"));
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
        result.put("attachments", db.list("SELECT id,file_name,content_type,material_type,effective_date,reason,"
                + "replaces_attachment_id,superseded_by_attachment_id,byte_size,sha256,created_at "
                + "FROM hr_contract_attachments WHERE organization_id=? AND contract_id=? ORDER BY created_at,id",
                organizationId, id));
        result.put("supplements", supplementView(organizationId, id));
        result.put("events", db.list("SELECT id,event_type,reason,effective_date,before_json,after_json,"
                + "attachment_id,created_at FROM hr_contract_events WHERE organization_id=? AND contract_id=? "
                + "ORDER BY created_at,id", organizationId, id));
        result.put("terms", db.list("SELECT id,effective_date,end_date,open_ended,termination_date,termination_reason,"
                + "row_version,updated_at FROM hr_contract_terms WHERE organization_id=? AND contract_id=? "
                + "ORDER BY effective_date,id", organizationId, id));
        return result;
    }

    private List<Map<String,Object>> contractRows(String organizationId, String employeeId) {
        List<Map<String,Object>> result = new ArrayList<>();
        for (var row : db.list("SELECT id,employee_id,contract_code,start_date,end_date,renewal_of_contract_id,row_version,"
                + "created_at,updated_at FROM hr_contracts WHERE organization_id=? AND employee_id=? ORDER BY start_date,id",
                organizationId, employeeId)) {
            Map<String,Object> item = new LinkedHashMap<>(row);
            item.put("attachments", db.list("SELECT id,file_name,content_type,material_type,effective_date,reason,"
                    + "replaces_attachment_id,superseded_by_attachment_id,byte_size,sha256,created_at "
                    + "FROM hr_contract_attachments WHERE organization_id=? AND contract_id=? ORDER BY created_at,id",
                    organizationId, s(row, "id")));
            item.put("terms", db.list("SELECT id,effective_date,end_date,open_ended,termination_date,termination_reason "
                    + "FROM hr_contract_terms WHERE organization_id=? AND contract_id=? ORDER BY effective_date,id",
                    organizationId, s(row, "id")));
            item.put("supplements", supplementView(organizationId, s(row, "id")));
            item.put("events", db.list("SELECT id,event_type,reason,effective_date,attachment_id,created_at "
                    + "FROM hr_contract_events WHERE organization_id=? AND contract_id=? ORDER BY created_at,id",
                    organizationId, s(row, "id")));
            result.add(item);
        }
        return result;
    }

    private void insertSupplements(Actor actor, String contractId, String employeeId,
                                   Map<String,Object> input, HrContractPdfService.Parsed parsed) {
        Map<String,Object> values = new LinkedHashMap<>();
        boolean any = false;
        for (String field : HrContractPdfService.SUPPLEMENT_FIELDS) {
            Object raw = input.containsKey(field) ? input.get(field) : parsed.fields().get(field);
            if ("signingDate".equals(field)) {
                if (raw == null || String.valueOf(raw).isBlank()) {
                    values.put(field, null);
                } else {
                    LocalDate date;
                    try { date = LocalDate.parse(String.valueOf(raw).strip()); }
                    catch (RuntimeException error) { throw invalid("签署日期格式不正确"); }
                    values.put(field, Date.valueOf(date));
                    any = true;
                }
            } else {
                String text = optionalText(raw, HrContractPdfService.LABELS.get(field), 4000);
                values.put(field, text);
                any = any || text != null;
            }
        }
        if (!any) return;
        StringBuilder columns = new StringBuilder();
        StringBuilder marks = new StringBuilder();
        List<Object> args = new ArrayList<>();
        args.add(actor.organizationId()); args.add(contractId); args.add(employeeId);
        columns.append("organization_id,contract_id,employee_id");
        marks.append("?,?,?");
        for (String field : HrContractPdfService.SUPPLEMENT_FIELDS) {
            columns.append(',').append(snake(field));
            marks.append(",?");
            args.add(values.get(field));
        }
        db.update("INSERT INTO hr_contract_supplements(" + columns + ") VALUES(" + marks + ")", args.toArray());
    }

    private Map<String,Object> supplementView(String organizationId, String contractId) {
        Map<String,Object> row = db.find("SELECT work_content,work_location,probation_period,probation_salary,"
                + "regular_salary,salary_structure,pay_day,working_hours,leave_arrangement,social_insurance,benefits,"
                + "labor_protection,other_terms,signing_date FROM hr_contract_supplements "
                + "WHERE organization_id=? AND contract_id=?", organizationId, contractId);
        Map<String,Object> result = new LinkedHashMap<>();
        for (String field : HrContractPdfService.SUPPLEMENT_FIELDS) {
            result.put(field, row == null ? null : row.get(field));
        }
        return result;
    }

    private static String snake(String camel) {
        return camel.replaceAll("([a-z])([A-Z])", "$1_$2").toLowerCase(Locale.ROOT);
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
