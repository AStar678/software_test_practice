package cn.pandora.sms;

import cn.pandora.common.ApiException;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

import static cn.pandora.common.Db.s;

/**
 * Phone gateway contract. Authenticated by a shared token, not a user session: the gateway is a
 * machine, and it can only read pending rows and acknowledge them.
 */
@RestController
@RequestMapping("/api/v1/gateway/sms")
public class SmsGatewayController {
    private final cn.pandora.hr.ContractSmsService contracts;
    private final SmsSettings settings;
    private final SmsOutboxRepository repository;

    public SmsGatewayController(SmsSettings settings, SmsOutboxRepository repository, cn.pandora.hr.ContractSmsService contracts) {
        this.contracts=contracts;
        this.settings = settings;
        this.repository = repository;
    }

    @GetMapping("/pending")
    public Map<String, Object> pending(
            @RequestHeader(value = "X-Gateway-Token", required = false) String token,
            @RequestParam(defaultValue = "5") int limit) {
        requireGateway(token);
        settings.recordGatewaySeen();
        repository.reclaimStale();
        contracts.cancelObsoleteQueued();
        List<Map<String, Object>> items = new ArrayList<>();
        for (Map<String, Object> row : repository.pending(Math.max(1, Math.min(10, limit)))) {
            String id = s(row, "id");
            if (!repository.claim(id)) continue;
            items.add(Map.of(
                    "id", id,
                    "phone", s(row, "recipient"),
                    "content", s(row, "content")));
        }
        return Map.of("items", items);
    }

    @PostMapping("/{id}/ack")
    public Map<String, Object> acknowledge(
            @RequestHeader(value = "X-Gateway-Token", required = false) String token,
            @PathVariable String id,
            @RequestBody Map<String, Object> input) {
        requireGateway(token);
        String status = Objects.toString(input.get("status"), "").toUpperCase(Locale.ROOT);
        int resultCode = input.get("resultCode") instanceof Number number ? number.intValue() : -1;
        String detail = Objects.toString(input.get("detail"), "");
        if (detail.length() > 255) detail = detail.substring(0, 255);
        if ("SENT".equals(status)) {
            repository.markSent(id, resultCode, detail);
        } else if ("FAILED".equals(status)) {
            repository.markFailed(id, resultCode, detail);
        } else {
            throw new ApiException(400, "INVALID_INPUT", "status 只能是 SENT 或 FAILED");
        }
        return Map.of("ok", true);
    }

    private void requireGateway(String token) {
        if (!settings.gatewayEnabled()) {
            throw new ApiException(503, "GATEWAY_DISABLED", "网关接口未启用");
        }
        if (!settings.tokenMatches(token)) {
            throw new ApiException(401, "GATEWAY_UNAUTHORIZED", "网关令牌无效");
        }
    }
}
