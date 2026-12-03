package cn.pandora.hr;

import cn.pandora.auth.Actor;
import cn.pandora.common.ModuleWrites;
import org.springframework.web.bind.annotation.*;

import java.util.Map;

@RestController
@RequestMapping("/api/v1/admin/hr-access")
public class HrAdminController {
    private final HrAccessService access;
    private final ModuleWrites writes;

    public HrAdminController(HrAccessService access, ModuleWrites writes) {
        this.access = access;
        this.writes = writes;
    }

    @GetMapping
    public Map<String,Object> grants(@RequestAttribute("actor") Actor actor) {
        return access.grants(actor);
    }

    @PutMapping("/{employeeId}")
    public Map<String,Object> grant(@RequestAttribute("actor") Actor actor, @PathVariable String employeeId,
                                    @RequestHeader(value="Idempotency-Key", required=false) String key) {
        Map<String,Object> body = Map.of("employeeId", employeeId);
        return writes.run(actor, key, "PUT /admin/hr-access/" + employeeId, body, null,
                ModuleWrites.Module.HR,
                () -> requireAdmin(actor),
                () -> access.grant(actor, employeeId));
    }

    @DeleteMapping("/{employeeId}")
    public Map<String,Object> revoke(@RequestAttribute("actor") Actor actor, @PathVariable String employeeId,
                                     @RequestHeader(value="Idempotency-Key", required=false) String key) {
        Map<String,Object> body = Map.of("employeeId", employeeId);
        return writes.run(actor, key, "DELETE /admin/hr-access/" + employeeId, body, null,
                ModuleWrites.Module.HR,
                () -> requireAdmin(actor),
                () -> access.revoke(actor, employeeId));
    }

    private static void requireAdmin(Actor actor) {
        if (!actor.administrator()) throw new cn.pandora.common.ApiException(403, "FORBIDDEN", "需要独立管理员身份");
    }
}
