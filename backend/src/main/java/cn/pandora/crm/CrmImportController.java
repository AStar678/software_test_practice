package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.ModuleWrites;
import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;

/** The independent administrator's fixed store import workflow. */
@RestController
@RequestMapping("/api/v1/admin/crm/imports")
public class CrmImportController {
    private final CrmImportService imports;
    private final CrmPermissions permissions;
    private final ModuleWrites writes;

    public CrmImportController(CrmImportService imports, CrmPermissions permissions,
                               ModuleWrites writes) {
        this.imports = imports;
        this.permissions = permissions;
        this.writes = writes;
    }

    @PostMapping(value="/workbook", consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> inspect(@RequestAttribute("actor") Actor actor,
                                      @RequestPart("file") MultipartFile file) {
        return imports.inspect(actor, file.getOriginalFilename(), bytes(file));
    }

    @PostMapping(consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> preview(@RequestAttribute("actor") Actor actor,
                                      @RequestHeader(value="Idempotency-Key", required=false) String key,
                                      @RequestParam(value="sheet", required=false) String sheet,
                                      @RequestPart("file") MultipartFile file,
                                      @RequestParam Map<String,String> params) {
        if (params.keySet().stream().anyMatch(Set.of("sourceKey", "sourceName", "nameColumn",
                "recordColumn", "labels", "labelsJson")::contains))
            throw new ApiException(400, "FIXED_STORE_IMPORT_REQUIRED",
                    "请上传固定商城 Excel，无需选择来源或配置列");
        byte[] content = bytes(file);
        Map<String,Object> body = new LinkedHashMap<>();
        body.put("sheet", sheet);
        body.put("fileName", file.getOriginalFilename());
        body.put("sha256", CrmImportService.sha256(content));
        return writes.run(actor, key, "POST /admin/crm/imports", body, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> permissions.requireImportOperator(actor),
                () -> imports.preview(actor, sheet, file.getOriginalFilename(), content));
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
        return writes.run(actor, key, "PUT /admin/crm/imports/" + id + "/resolutions", input, match,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> permissions.requireImportOperator(actor),
                () -> imports.resolve(actor, id, match, input));
    }

    @PostMapping("/{id}/confirm")
    public Map<String,Object> confirm(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                      @RequestHeader(value="Idempotency-Key", required=false) String key,
                                      @RequestHeader(value="If-Match", required=false) String match) {
        return writes.run(actor, key, "POST /admin/crm/imports/" + id + "/confirm", Map.of("batchId", id), match,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> permissions.requireImportOperator(actor),
                () -> imports.confirm(actor, id, match));
    }

    private static byte[] bytes(MultipartFile file) {
        if (file == null || file.isEmpty()) throw new ApiException(400, "INVALID_WORKBOOK", "请选择 Excel 文件");
        try { return file.getBytes(); }
        catch (IOException error) { throw new ApiException(400, "INVALID_WORKBOOK", "无法读取上传文件"); }
    }
}
