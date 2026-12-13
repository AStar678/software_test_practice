package cn.pandora.hr;

import cn.pandora.auth.Actor;
import cn.pandora.admin.OrganizationPlans;
import cn.pandora.common.ModuleWrites;
import org.springframework.http.ContentDisposition;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.Map;

@RestController
@RequestMapping("/api/v1/hr")
public class HrController {
    private final HrService hr;
    private final HrAccessService access;
    private final HrOnboardingService onboarding;
    private final HrContractPdfService pdf;
    private final ModuleWrites writes;
    private final OrganizationPlans plans;

    public HrController(HrService hr, HrAccessService access, HrOnboardingService onboarding,
                        HrContractPdfService pdf, ModuleWrites writes, OrganizationPlans plans) {
        this.hr = hr;
        this.access = access;
        this.onboarding = onboarding;
        this.pdf = pdf;
        this.writes = writes;
        this.plans = plans;
    }

    @GetMapping("/employees")
    public Map<String,Object> employees(@RequestAttribute("actor") Actor actor, @RequestParam Map<String,String> filters) {
        return hr.directory(actor, filters);
    }

    @GetMapping("/employees/{id}")
    public Map<String,Object> employee(@RequestAttribute("actor") Actor actor, @PathVariable String id) {
        return hr.employee(actor, id);
    }

    @PatchMapping("/employees/{id}/position")
    public Map<String,Object> position(@RequestAttribute("actor") Actor actor,@PathVariable String id,
            @RequestHeader(value="Idempotency-Key",required=false) String key,
            @RequestBody Map<String,Object> input) {
        if(input.size()!=1 || !(input.get("positionId") instanceof String positionId))
            throw new cn.pandora.common.ApiException(400,"INVALID_INPUT","请选择展示职位");
        return writes.run(actor,key,"PATCH /hr/employees/"+id+"/position",input,null,
                ModuleWrites.Module.HR,()->hr.requireEmployee(actor,id),
                ()->plans.changePosition(actor,id,positionId));
    }

    @PatchMapping("/employees/{id}")
    public Map<String,Object> updateEmployee(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                             @RequestHeader(value="Idempotency-Key", required=false) String key,
                                             @RequestHeader(value="If-Match", required=false) String match,
                                             @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PATCH /hr/employees/" + id, input, match,
                ModuleWrites.Module.HR,
                () -> hr.requireEmployee(actor, id),
                () -> hr.updateEmployee(actor, id, match, input));
    }

    @GetMapping("/employees/{id}/contracts")
    public Map<String,Object> contracts(@RequestAttribute("actor") Actor actor, @PathVariable String id) {
        return hr.contracts(actor, id);
    }

    @GetMapping("/contracts/template")
    public ResponseEntity<byte[]> template(@RequestAttribute("actor") Actor actor) {
        access.require(actor);
        return templateResponse();
    }

    @GetMapping("/onboarding/template")
    public ResponseEntity<byte[]> onboardingTemplate(@RequestAttribute("actor") Actor actor) {
        access.require(actor);
        return templateResponse();
    }

    @PostMapping(value="/onboarding/preview", consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> preview(@RequestAttribute("actor") Actor actor,
                                      @RequestPart("file") MultipartFile file) {
        access.require(actor);
        HrContractPdfService.Parsed parsed = onboarding.preview(file);
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("fileName", parsed.fileName());
        result.put("byteSize", parsed.byteSize());
        result.put("sha256", parsed.sha256());
        result.put("fields", parsed.fields());
        return result;
    }

    @PostMapping(value="/onboarding", consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> onboard(@RequestAttribute("actor") Actor actor,
                                      @RequestPart("payload") Map<String,Object> payload,
                                      @RequestPart("file") MultipartFile file,
                                      @RequestHeader(value="Idempotency-Key", required=false) String key) throws IOException {
        Map<String,Object> body = new LinkedHashMap<>(payload);
        body.put("fileSha256", sha256(file.getBytes()));
        return writes.runOutcome(actor, key, "POST /hr/onboarding", body, null,
                ModuleWrites.Module.HR,
                () -> access.require(actor),
                () -> {
                    var outcome = onboarding.onboardHr(actor, payload, file);
                    return new ModuleWrites.Outcome(outcome.replayable(), outcome.oneTimeOnly());
                });
    }

    @PostMapping(value="/employees/{id}/contracts", consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> createContract(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                             @RequestPart("payload") Map<String,Object> payload,
                                             @RequestPart("file") MultipartFile file,
                                             @RequestHeader(value="Idempotency-Key", required=false) String key) throws IOException {
        Map<String,Object> body = new LinkedHashMap<>(payload);
        body.put("fileSha256", sha256(file.getBytes()));
        return writes.run(actor, key, "POST /hr/employees/" + id + "/contracts", body, null,
                ModuleWrites.Module.HR,
                () -> hr.requireEmployee(actor, id),
                () -> hr.createContractWithPdf(actor, id, payload, file));
    }

    @GetMapping("/contracts/{id}")
    public Map<String,Object> contract(@RequestAttribute("actor") Actor actor, @PathVariable String id) {
        return hr.contract(actor, id);
    }

    @PostMapping("/contracts/{id}/corrections")
    public Map<String,Object> correctContract(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                              @RequestHeader(value="Idempotency-Key", required=false) String key,
                                              @RequestHeader(value="If-Match", required=false) String match,
                                              @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /hr/contracts/" + id + "/corrections", input, match,
                ModuleWrites.Module.HR,
                () -> hr.requireContract(actor, id),
                () -> hr.correctContract(actor, id, match, input));
    }

    @PostMapping(value="/contracts/{id}/materials", consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> addMaterial(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                          @RequestPart("payload") Map<String,Object> payload,
                                          @RequestPart("file") MultipartFile file,
                                          @RequestHeader(value="Idempotency-Key", required=false) String key,
                                          @RequestHeader(value="If-Match", required=false) String match) throws IOException {
        Map<String,Object> body = new LinkedHashMap<>(payload);
        body.put("fileSha256", sha256(file.getBytes()));
        return writes.run(actor, key, "POST /hr/contracts/" + id + "/materials", body, match,
                ModuleWrites.Module.HR,
                () -> hr.requireContract(actor, id),
                () -> hr.addMaterial(actor, id, match, payload, file));
    }

    @PatchMapping("/contracts/{id}")
    public Map<String,Object> updateContractRetired(@RequestAttribute("actor") Actor actor, @PathVariable String id) {
        access.require(actor);
        throw new cn.pandora.common.ApiException(410, "CONTRACT_CORRECTION_REQUIRED",
                "合同登记信息必须通过带原因的更正入口维护");
    }

    @PostMapping(value="/contracts/{id}/attachments", consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> uploadRetired(@RequestAttribute("actor") Actor actor, @PathVariable String id) {
        access.require(actor);
        throw new cn.pandora.common.ApiException(410, "CONTRACT_MATERIAL_REQUIRED",
                "合同附件必须通过材料归档入口提交");
    }

    @GetMapping("/attachments/{id}/download")
    public ResponseEntity<byte[]> download(@RequestAttribute("actor") Actor actor, @PathVariable String id) {
        Map<String,Object> attachment = hr.download(actor, id);
        byte[] content = (byte[]) attachment.get("content");
        String fileName = String.valueOf(attachment.getOrDefault("fileName", "contract.pdf"));
        ContentDisposition disposition = ContentDisposition.attachment()
                .filename(fileName, StandardCharsets.UTF_8).build();
        return ResponseEntity.ok()
                .contentType(MediaType.APPLICATION_PDF)
                .contentLength(content.length)
                .header(HttpHeaders.CONTENT_DISPOSITION, disposition.toString())
                .header(HttpHeaders.CACHE_CONTROL, "no-store")
                .body(content);
    }

    @GetMapping("/contracts/expiry")
    public Map<String,Object> expiry(@RequestAttribute("actor") Actor actor, @RequestParam Map<String,String> filters) {
        return hr.expiring(actor, filters);
    }

    private ResponseEntity<byte[]> templateResponse() {
        byte[] content = pdf.template();
        return ResponseEntity.ok()
                .contentType(MediaType.APPLICATION_PDF)
                .contentLength(content.length)
                .header(HttpHeaders.CONTENT_DISPOSITION,
                        "attachment; filename=\"labor-contract-" + pdf.templateVersion() + ".pdf\"")
                .header(HttpHeaders.CACHE_CONTROL, "no-store")
                .body(content);
    }

    private static String sha256(byte[] content) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(content));
        } catch (Exception error) {
            throw new IllegalStateException("无法计算附件摘要", error);
        }
    }
}
