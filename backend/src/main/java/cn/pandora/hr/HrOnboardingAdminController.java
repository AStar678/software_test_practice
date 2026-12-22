package cn.pandora.hr;

import cn.pandora.auth.Access;
import cn.pandora.auth.Actor;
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

/** Administrator-only first-HR and founder initialization entry points. */
@RestController
@RequestMapping("/api/v1/admin/hr-onboarding")
public class HrOnboardingAdminController {
    private final HrOnboardingService onboarding;
    private final HrContractPdfService pdf;
    private final HrAccessService hrAccess;
    private final Access access;
    private final ModuleWrites writes;

    public HrOnboardingAdminController(HrOnboardingService onboarding, HrContractPdfService pdf,
                                       HrAccessService hrAccess, Access access, ModuleWrites writes) {
        this.onboarding = onboarding;
        this.pdf = pdf;
        this.hrAccess = hrAccess;
        this.access = access;
        this.writes = writes;
    }

    @GetMapping("/context")
    public Map<String,Object> context(@RequestAttribute("actor") Actor actor) {
        return onboarding.adminContext(actor);
    }

    @GetMapping("/template")
    public ResponseEntity<byte[]> template(@RequestAttribute("actor") Actor actor) {
        access.requireAdmin(actor);
        return templateResponse();
    }

    @PostMapping(value="/preview", consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> preview(@RequestAttribute("actor") Actor actor,
                                      @RequestPart("file") MultipartFile file) {
        access.requireAdmin(actor);
        return previewResponse(onboarding.preview(file));
    }

    @PostMapping(value="/first-hr", consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> firstHr(@RequestAttribute("actor") Actor actor,
                                      @RequestPart("payload") Map<String,Object> payload,
                                      @RequestPart("file") MultipartFile file,
                                      @RequestHeader(value="Idempotency-Key", required=false) String key) throws IOException {
        return submit(actor, "POST /admin/hr-onboarding/first-hr", payload, file, key,
                () -> onboarding.onboardFirstHr(actor, payload, file));
    }

    @PostMapping(value="/founder", consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> founder(@RequestAttribute("actor") Actor actor,
                                      @RequestPart("payload") Map<String,Object> payload,
                                      @RequestPart("file") MultipartFile file,
                                      @RequestHeader(value="Idempotency-Key", required=false) String key) throws IOException {
        return submit(actor, "POST /admin/hr-onboarding/founder", payload, file, key,
                () -> onboarding.initializeFounder(actor, payload, file));
    }

    private ResponseEntity<byte[]> templateResponse() {
        byte[] content = pdf.template();
        return ResponseEntity.ok()
                .contentType(MediaType.parseMediaType(HrContractPdfService.DOCX_MEDIA_TYPE))
                .contentLength(content.length)
                .header(HttpHeaders.CONTENT_DISPOSITION,
                        "attachment; filename=\"" + pdf.templateFileName() + "\"")
                .header(HttpHeaders.CACHE_CONTROL, "no-store")
                .body(content);
    }

    static Map<String,Object> previewResponse(HrContractPdfService.Parsed parsed) {
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("fileName", parsed.fileName());
        result.put("mediaType", parsed.mediaType());
        result.put("byteSize", parsed.byteSize());
        result.put("sha256", parsed.sha256());
        result.put("fields", parsed.fields());
        return result;
    }

    private Map<String,Object> submit(Actor actor, String scope, Map<String,Object> payload,
                                      MultipartFile file, String key,
                                      java.util.function.Supplier<cn.pandora.common.Writes.Outcome> work) throws IOException {
        Map<String,Object> body = new LinkedHashMap<>(payload);
        body.put("fileSha256", sha256(file.getBytes()));
        return writes.runOutcome(actor, key, scope, body, null, ModuleWrites.Module.HR,
                () -> access.requireAdmin(actor),
                () -> {
                    var outcome = work.get();
                    return new ModuleWrites.Outcome(outcome.replayable(), outcome.oneTimeOnly());
                });
    }

    private static String sha256(byte[] content) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(content));
        } catch (Exception error) {
            throw new IllegalStateException("无法计算附件摘要", error);
        }
    }
}
