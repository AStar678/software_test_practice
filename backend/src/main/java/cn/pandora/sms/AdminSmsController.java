package cn.pandora.sms;

import cn.pandora.auth.Access;
import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestAttribute;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Administrator console entry point. The recipient is never supplied by the client: every message
 * goes to the single configured administrator phone, so a leaked console session cannot turn this
 * into a bulk SMS gateway.
 */
@RestController
@RequestMapping("/api/v1/admin/sms")
public class AdminSmsController {
    private final Access access;
    private final SmsSettings settings;
    private final SmsOutboxRepository repository;
    private final SmsSender sender;

    public AdminSmsController(Access access, SmsSettings settings,
                              SmsOutboxRepository repository, SmsSender sender) {
        this.access = access;
        this.settings = settings;
        this.repository = repository;
        this.sender = sender;
    }

    @GetMapping
    public Map<String, Object> status(@RequestAttribute("actor") Actor actor) {
        access.requireAdmin(actor);
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("configured", settings.adminConfigured());
        body.put("recipient", SmsSettings.maskPhone(settings.adminPhone()));
        body.put("dailyLimit", settings.dailyLimit());
        body.put("perMinuteLimit", settings.perMinuteLimit());
        body.put("todayCount", repository.countToday(actor.organizationId()));
        body.put("gatewayEnabled", settings.gatewayEnabled());
        body.put("recent", repository.recent(actor.organizationId(), 10));
        return body;
    }

    @PostMapping
    public Map<String, Object> send(@RequestAttribute("actor") Actor actor,
                                    @RequestHeader(value = "Idempotency-Key", required = false) String key,
                                    @RequestBody Map<String, Object> input) {
        access.requireAdmin(actor);
        if (key == null || !key.matches("[A-Za-z0-9._:-]{8,80}")) {
            throw new ApiException(400, "IDEMPOTENCY_KEY_REQUIRED", "请提供8至80位 Idempotency-Key");
        }
        if (!settings.adminConfigured()) {
            throw new ApiException(409, "SMS_NOT_CONFIGURED", "未配置管理员手机号（pandora.sms.admin-phone）");
        }
        String content = input.get("content") == null ? "" : input.get("content").toString().trim();
        if (content.isEmpty() || content.length() > 200) {
            throw new ApiException(400, "INVALID_INPUT", "短信内容需为 1 至 200 字");
        }
        Map<String, Object> previous = repository.findByIdempotencyKey(actor.organizationId(), key);
        if (previous != null) return projection(previous);
        if (repository.countToday(actor.organizationId()) >= settings.dailyLimit()) {
            throw new ApiException(429, "SMS_DAILY_LIMIT", "今日短信已达上限");
        }
        if (repository.countLastMinute(actor.organizationId()) >= settings.perMinuteLimit()) {
            throw new ApiException(429, "SMS_RATE_LIMIT", "发送过于频繁，请稍后再试");
        }
        SmsSendResult result;
        try {
            result = sender.send(actor.organizationId(), settings.adminPhone(),
                    content, key, actor.id());
        } catch (org.springframework.dao.DuplicateKeyException duplicate) {
            // Two identical requests raced past the pre-check; the loser replays the winner's row.
            Map<String, Object> existing = repository.findByIdempotencyKey(actor.organizationId(), key);
            if (existing == null) throw duplicate;
            return projection(existing);
        }
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("id", result.id());
        body.put("status", result.status());
        body.put("recipient", SmsSettings.maskPhone(settings.adminPhone()));
        body.put("detail", result.detail());
        return body;
    }

    private Map<String, Object> projection(Map<String, Object> row) {
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("id", row.get("id"));
        body.put("status", row.get("status"));
        Object recipient = row.get("recipient");
        body.put("recipient", SmsSettings.maskPhone(recipient == null ? null : recipient.toString()));
        body.put("detail", row.get("resultDetail"));
        return body;
    }
}
