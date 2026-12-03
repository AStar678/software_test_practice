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
    private final ModuleWrites writes;
    private final OrganizationPlans plans;

    public HrController(HrService hr, ModuleWrites writes, OrganizationPlans plans) {
        this.hr = hr;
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

    @PostMapping("/employees/{id}/contracts")
    public Map<String,Object> createContract(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                             @RequestHeader(value="Idempotency-Key", required=false) String key,
                                             @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /hr/employees/" + id + "/contracts", input, null,
                ModuleWrites.Module.HR,
                () -> hr.requireEmployee(actor, id),
                () -> hr.createContract(actor, id, input));
    }

    @GetMapping("/contracts/{id}")
    public Map<String,Object> contract(@RequestAttribute("actor") Actor actor, @PathVariable String id) {
        return hr.contract(actor, id);
    }

    @PatchMapping("/contracts/{id}")
    public Map<String,Object> updateContract(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                             @RequestHeader(value="Idempotency-Key", required=false) String key,
                                             @RequestHeader(value="If-Match", required=false) String match,
                                             @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PATCH /hr/contracts/" + id, input, match,
                ModuleWrites.Module.HR,
                () -> hr.requireContract(actor, id),
                () -> hr.updateContract(actor, id, match, input));
    }

    @PostMapping(value="/contracts/{id}/attachments", consumes=MediaType.MULTIPART_FORM_DATA_VALUE)
    public Map<String,Object> upload(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                     @RequestHeader(value="Idempotency-Key", required=false) String key,
                                     @RequestHeader(value="If-Match", required=false) String match,
                                     @RequestPart("file") MultipartFile file) throws IOException {
        Map<String,Object> body = new LinkedHashMap<>();
        body.put("contractId", id);
        body.put("fileName", file.getOriginalFilename());
        body.put("byteSize", file.getSize());
        body.put("sha256", sha256(file.getBytes()));
        return writes.run(actor, key, "POST /hr/contracts/" + id + "/attachments", body, match,
                ModuleWrites.Module.HR,
                () -> hr.requireContract(actor, id),
                () -> hr.addAttachment(actor, id, match, file));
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

    private static String sha256(byte[] content) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(content));
        } catch (Exception error) {
            throw new IllegalStateException("无法计算附件摘要", error);
        }
    }
}
