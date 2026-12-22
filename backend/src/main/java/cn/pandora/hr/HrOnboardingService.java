package cn.pandora.hr;

import cn.pandora.admin.OrganizationService;
import cn.pandora.auth.Actor;
import cn.pandora.auth.Access;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import cn.pandora.common.Writes;
import org.springframework.stereotype.Service;
import org.springframework.web.multipart.MultipartFile;

import java.time.Clock;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

import static cn.pandora.common.Db.n;
import static cn.pandora.common.Db.s;

/** One transactional employee + organization + signed-contract command. */
@Service
public class HrOnboardingService {
    private static final Set<String> ORGANIZATION_FIELDS = Set.of(
            "displayName", "phone", "placementType", "departmentId", "teamId", "positionId", "hireDate", "idCardNo");
    private static final Set<String> CONTRACT_FIELDS = contractFields();

    private final Db db;
    private final OrganizationService organization;
    private final HrAccessService hrAccess;
    private final HrService hr;
    private final HrContractPdfService pdf;
    private final Access access;
    private final Clock clock;

    public HrOnboardingService(Db db, OrganizationService organization, HrAccessService hrAccess,
                               HrService hr, HrContractPdfService pdf, Access access, Clock clock) {
        this.db = db;
        this.organization = organization;
        this.hrAccess = hrAccess;
        this.hr = hr;
        this.pdf = pdf;
        this.access = access;
        this.clock = clock;
    }

    public HrContractPdfService.Parsed preview(MultipartFile file) {
        return pdf.parse(file);
    }

    private static Set<String> contractFields() {
        Set<String> fields = new java.util.LinkedHashSet<>(Set.of(
                "contractCode", "startDate", "endDate", "signedConfirmed", "termType"));
        fields.addAll(HrContractPdfService.SUPPLEMENT_FIELDS);
        return Set.copyOf(fields);
    }

    public Map<String,Object> adminContext(Actor actor) {
        access.requireAdmin(actor);
        var company = db.one("SELECT founder_employee_id FROM organizations WHERE id=?", actor.organizationId());
        long activeEmployees = n(db.one("SELECT COUNT(*) AS c FROM users u JOIN principals p "
                + "ON p.organization_id=u.organization_id AND p.id=u.id AND p.account_type='employee' "
                + "WHERE u.organization_id=? AND u.active=1 AND p.active=1", actor.organizationId()), "c");
        return Map.of("hasEffectiveHr", hrAccess.hasEffectiveHr(actor.organizationId()),
                "hasFounder", company != null && company.get("founderEmployeeId") != null,
                "activeEmployees", activeEmployees,
                "templateVersion", pdf.templateVersion());
    }

    public Writes.Outcome onboardHr(Actor actor, Map<String,Object> payload, MultipartFile file) {
        hrAccess.require(actor);
        if (actor.administrator()) throw forbidden();
        requirePlacement(payload, false);
        return create(actor, payload, file, false, false);
    }

    public Writes.Outcome onboardFirstHr(Actor actor, Map<String,Object> payload, MultipartFile file) {
        access.requireAdmin(actor);
        if (hrAccess.hasEffectiveHr(actor.organizationId()))
            throw new ApiException(409, "HR_ALREADY_EXISTS", "公司已有有效授权人事，首位人事入口不可用");
        requirePlacement(payload, false);
        return create(actor, payload, file, true, false);
    }

    public Writes.Outcome initializeFounder(Actor actor, Map<String,Object> payload, MultipartFile file) {
        access.requireAdmin(actor);
        var company = db.one("SELECT founder_employee_id FROM organizations WHERE id=?", actor.organizationId());
        if (company == null || company.get("founderEmployeeId") != null)
            throw new ApiException(409, "FOUNDER_ALREADY_SET", "公司已有固定创始人");
        long activeEmployees = n(db.one("SELECT COUNT(*) AS c FROM users u JOIN principals p "
                + "ON p.organization_id=u.organization_id AND p.id=u.id AND p.account_type='employee' "
                + "WHERE u.organization_id=? AND u.active=1 AND p.active=1", actor.organizationId()), "c");
        if (activeEmployees > 0)
            throw new ApiException(409, "FOUNDER_INITIALIZATION_NOT_AVAILABLE",
                    "公司已有有效员工，请通过组织调整或人事入职办理");
        requirePlacement(payload, true);
        return create(actor, payload, file, false, true);
    }

    private Writes.Outcome create(Actor actor, Map<String,Object> payload, MultipartFile file,
                                  boolean grantFirstHr, boolean founderInitialization) {
        Set<String> allowed = new java.util.HashSet<>(ORGANIZATION_FIELDS);
        allowed.addAll(CONTRACT_FIELDS);
        if (!allowed.containsAll(payload.keySet())) throw invalid("请求含不支持的字段");
        if (!(payload.get("signedConfirmed") instanceof Boolean signed) || !signed)
            throw invalid("请确认劳动合同已由双方签署");
        requireContract(payload);
        HrContractPdfService.Parsed parsed = pdf.parse(file);
        Map<String,Object> match = new LinkedHashMap<>();
        match.put("employeeName", payload.get("displayName"));
        match.put("idCardNo", payload.get("idCardNo"));
        match.put("loginPhone", payload.get("phone"));
        match.put("actualHireDate", payload.get("hireDate"));
        match.put("contractCode", payload.get("contractCode"));
        match.put("startDate", payload.get("startDate"));
        match.put("endDate", payload.get("endDate"));
        for (String field : HrContractPdfService.SUPPLEMENT_FIELDS) {
            if (payload.containsKey(field)) match.put(field, payload.get(field));
        }
        pdf.requireMatching(parsed, match);

        Map<String,Object> orgInput = new LinkedHashMap<>();
        for (String field : ORGANIZATION_FIELDS) orgInput.put(field, payload.get(field));
        if (founderInitialization) orgInput.put("placementType", "founder");
        Writes.Outcome created = organization.createEmployee(actor, orgInput);
        String employeeId = String.valueOf(created.replayable().get("userId"));
        Map<String,Object> contractInput = new LinkedHashMap<>();
        for (String field : CONTRACT_FIELDS) {
            if (payload.containsKey(field)) contractInput.put(field, payload.get(field));
        }
        contractInput.put("contractCode", payload.get("contractCode"));
        contractInput.put("startDate", payload.get("startDate"));
        contractInput.put("endDate", payload.get("endDate"));
        Map<String,Object> contract = hr.createContractForOnboarding(actor, employeeId, contractInput, file);
        if (grantFirstHr) hrAccess.grant(actor, employeeId);

        Map<String,Object> replayable = new LinkedHashMap<>(created.replayable());
        replayable.put("contractId", contract.get("id"));
        if (grantFirstHr) replayable.put("hrAccessGranted", true);
        return new Writes.Outcome(replayable, created.oneTimeOnly());
    }

    private void requirePlacement(Map<String,Object> payload, boolean founder) {
        String placement = payload.get("placementType") instanceof String value ? value : "";
        if (founder) {
            if (!"founder".equals(placement)) throw invalid("创始人初始化只能创建固定创始人");
            return;
        }
        if ("founder".equals(placement))
            throw new ApiException(409, "FOUNDER_INITIALIZATION_REQUIRED", "创始人只能通过创始人初始化办理");
        if (!Set.of("employee", "team_head", "department_head").contains(placement))
            throw invalid("请选择合法的组织身份");
        String hire = payload.get("hireDate") instanceof String value ? value : "";
        if (hire.isBlank()) throw invalid("请填写真实入职日期");
    }

    private void requireContract(Map<String,Object> payload) {
        if (blank(payload.get("contractCode"))) throw invalid("请填写合同编号");
        if (blank(payload.get("startDate"))) throw invalid("请填写合同开始日期");
    }

    private static boolean blank(Object value) {
        return value == null || String.valueOf(value).isBlank();
    }

    private static ApiException invalid(String message) {
        return new ApiException(400, "INVALID_ONBOARDING", message);
    }

    private static ApiException forbidden() {
        return new ApiException(403, "FORBIDDEN", "管理员请使用管理员初始化入口");
    }
}
