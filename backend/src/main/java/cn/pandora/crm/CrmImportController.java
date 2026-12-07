package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.ModuleWrites;
import org.springframework.http.ContentDisposition;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestAttribute;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RequestPart;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Founder-only source-template maintenance and Excel import. Workbook preview/confirmation never
 * bypasses the idempotent module-write fence: a retry returns the stored outcome and a later
 * authority/template change invalidates the cached result.
 */
@RestController
@RequestMapping("/api/v1/crm")
public class CrmImportController {
    private final CrmTemplateService templates;
    private final CrmImportService imports;
    private final CrmPermissions permissions;
    private final ModuleWrites writes;

    public CrmImportController(CrmTemplateService templates, CrmImportService imports,
                               CrmPermissions permissions, ModuleWrites writes) {
        this.templates = templates;
        this.imports = imports;
        this.permissions = permissions;
        this.writes = writes;
    }

    @GetMapping("/source-templates")
    public Map<String,Object> templates(@RequestAttribute("actor") Actor actor) {
        return templates.list(actor);
    }

    @GetMapping("/source-templates/{sourceKey}")
    public Map<String,Object> template(@RequestAttribute("actor") Actor actor, @PathVariable String sourceKey) {
        return templates.template(actor, sourceKey);
    }

    @PutMapping("/source-templates/{sourceKey}")
    public Map<String,Object> saveTemplate(@RequestAttribute("actor") Actor actor, @PathVariable String sourceKey,
                                           @RequestHeader(value="Idempotency-Key", required=false) String key,
                                           @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PUT /crm/source-templates/" + sourceKey, input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> permissions.requireFounder(actor),
                () -> templates.save(actor, sourceKey, input));
    }

    @GetMapping("/source-templates/{sourceKey}/workbook")
    public ResponseEntity<byte[]> templateWorkbook(@RequestAttribute("actor") Actor actor,
                                                   @PathVariable String sourceKey) {
        CrmTemplateService.TemplateFile file = templates.workbook(actor, sourceKey);
        ContentDisposition disposition = ContentDisposition.attachment()
                .filename(file.fileName(), StandardCharsets.UTF_8).build();
        return ResponseEntity.ok()
                .header(HttpHeaders.CONTENT_DISPOSITION, disposition.toString())
                .contentType(MediaType.parseMediaType(
                        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"))
                .body(file.content());
    }

    @PostMapping(value="/imports/workbook", consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> inspect(@RequestAttribute("actor") Actor actor,
                                      @RequestPart("file") MultipartFile file) {
        return imports.inspect(actor, file.getOriginalFilename(), bytes(file));
    }

    @PostMapping(value="/imports", consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> preview(@RequestAttribute("actor") Actor actor,
                                      @RequestHeader(value="Idempotency-Key", required=false) String key,
                                      @RequestParam("sourceKey") String sourceKey,
                                      @RequestParam(value="sheet", required=false) String sheet,
                                      @RequestPart("file") MultipartFile file) {
        byte[] content = bytes(file);
        String fileName = file.getOriginalFilename();
        Map<String,Object> body = new LinkedHashMap<>();
        body.put("sourceKey", sourceKey);
        body.put("sheet", sheet);
        body.put("fileName", fileName);
        body.put("byteSize", content.length);
        body.put("sha256", CrmImportService.sha256(content));
        return writes.run(actor, key, "POST /crm/imports", body, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> permissions.requireFounder(actor),
                () -> imports.preview(actor, sourceKey, sheet, fileName, content));
    }

    @GetMapping("/imports")
    public Map<String,Object> batches(@RequestAttribute("actor") Actor actor,
                                      @RequestParam Map<String,String> filters) {
        return imports.batches(actor, filters);
    }

    @GetMapping("/imports/{id}")
    public Map<String,Object> batch(@RequestAttribute("actor") Actor actor, @PathVariable String id) {
        return imports.batch(actor, id);
    }

    @PutMapping("/imports/{id}/resolutions")
    public Map<String,Object> resolve(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                      @RequestHeader(value="Idempotency-Key", required=false) String key,
                                      @RequestHeader(value="If-Match", required=false) String match,
                                      @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PUT /crm/imports/" + id + "/resolutions", input, match,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> permissions.requireFounder(actor),
                () -> imports.resolve(actor, id, match, input));
    }

    @PostMapping("/imports/{id}/confirm")
    public Map<String,Object> confirm(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                      @RequestHeader(value="Idempotency-Key", required=false) String key,
                                      @RequestHeader(value="If-Match", required=false) String match) {
        Map<String,Object> body = Map.of("batchId", id);
        return writes.run(actor, key, "POST /crm/imports/" + id + "/confirm", body, match,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> permissions.requireFounder(actor),
                () -> imports.confirm(actor, id, match));
    }

    private static byte[] bytes(MultipartFile file) {
        if (file == null || file.isEmpty()) throw new ApiException(400, "INVALID_WORKBOOK", "请选择 Excel 文件");
        try {
            return file.getBytes();
        } catch (IOException error) {
            throw new ApiException(400, "INVALID_WORKBOOK", "无法读取上传文件");
        }
    }
}
