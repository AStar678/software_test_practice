package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.ModuleWrites;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.util.LinkedHashMap;
import java.util.Map;

/** The same batch workflow, reached through role-specific PC routes. */
@RestController
@RequestMapping({"/api/v1/admin/crm/imports", "/api/v1/crm/pc-imports"})
public class CrmImportController {
    private final CrmImportService imports;
    private final CrmPermissions permissions;
    private final ModuleWrites writes;
    private final ObjectMapper mapper;

    public CrmImportController(CrmImportService imports, CrmPermissions permissions,
                               ModuleWrites writes, ObjectMapper mapper) {
        this.imports = imports;
        this.permissions = permissions;
        this.writes = writes;
        this.mapper = mapper;
    }

    @GetMapping("/sources")
    public Map<String,Object> sources(@RequestAttribute("actor") Actor actor) {
        return imports.sources(actor);
    }

    @PostMapping(value="/workbook", consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> inspect(@RequestAttribute("actor") Actor actor,
                                      @RequestPart("file") MultipartFile file) {
        return imports.inspect(actor, file.getOriginalFilename(), bytes(file));
    }

    @PostMapping(consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> preview(@RequestAttribute("actor") Actor actor,
                                      @RequestHeader(value="Idempotency-Key", required=false) String key,
                                      @RequestParam(value="sourceKey", required=false) String sourceKey,
                                      @RequestParam(value="sourceName", required=false) String sourceName,
                                      @RequestParam("sheet") String sheet,
                                      @RequestParam("nameColumn") String nameColumn,
                                      @RequestParam(value="recordColumn", required=false) String recordColumn,
                                      @RequestParam(value="labels", required=false) String labelsJson,
                                      @RequestPart("file") MultipartFile file) {
        byte[] content = bytes(file);
        Map<String,String> labels = labels(labelsJson);
        Map<String,Object> body = new LinkedHashMap<>();
        body.put("sourceKey", sourceKey);
        body.put("sourceName", sourceName);
        body.put("sheet", sheet);
        body.put("nameColumn", nameColumn);
        body.put("recordColumn", recordColumn);
        body.put("labels", labels);
        body.put("fileName", file.getOriginalFilename());
        body.put("sha256", CrmImportService.sha256(content));
        return writes.run(actor, key, "POST /pc-crm-imports", body, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> permissions.requireImportOperator(actor),
                () -> imports.preview(actor, sourceKey, sourceName, sheet, nameColumn, recordColumn,
                        labels, file.getOriginalFilename(), content));
    }

    @GetMapping
    public Map<String,Object> batches(@RequestAttribute("actor") Actor actor,
                                      @RequestParam Map<String,String> filters) {
        return imports.batches(actor, filters);
    }

    @GetMapping("/{id}")
    public Map<String,Object> batch(@RequestAttribute("actor") Actor actor, @PathVariable String id) {
        return imports.batch(actor, id);
    }

    @PutMapping("/{id}/resolutions")
    public Map<String,Object> resolve(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                      @RequestHeader(value="Idempotency-Key", required=false) String key,
                                      @RequestHeader(value="If-Match", required=false) String match,
                                      @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PUT /pc-crm-imports/" + id + "/resolutions", input, match,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> permissions.requireImportOperator(actor),
                () -> imports.resolve(actor, id, match, input));
    }

    @PostMapping("/{id}/confirm")
    public Map<String,Object> confirm(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                      @RequestHeader(value="Idempotency-Key", required=false) String key,
                                      @RequestHeader(value="If-Match", required=false) String match) {
        return writes.run(actor, key, "POST /pc-crm-imports/" + id + "/confirm", Map.of("batchId", id), match,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> permissions.requireImportOperator(actor),
                () -> imports.confirm(actor, id, match));
    }

    private Map<String,String> labels(String json) {
        if (json == null || json.isBlank()) return Map.of();
        try { return mapper.readValue(json, new TypeReference<>() {}); }
        catch (IOException error) { throw new ApiException(400, "INVALID_INPUT", "字段标签格式不正确"); }
    }

    private static byte[] bytes(MultipartFile file) {
        if (file == null || file.isEmpty()) throw new ApiException(400, "INVALID_WORKBOOK", "请选择 Excel 文件");
        try { return file.getBytes(); }
        catch (IOException error) { throw new ApiException(400, "INVALID_WORKBOOK", "无法读取上传文件"); }
    }
}
