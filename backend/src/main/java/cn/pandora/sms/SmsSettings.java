package cn.pandora.sms;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;

/**
 * SMS is intentionally single-recipient: the console can only reach the one administrator phone
 * configured here. There is no endpoint that accepts an arbitrary number.
 */
@Component
public class SmsSettings {
    private volatile String gatewayLastSeen;
    public String gatewayLastSeen() { return gatewayLastSeen; }
    public void recordGatewaySeen() { gatewayLastSeen=java.time.Instant.now().toString(); }
    private final String adminPhone;
    private final String gatewayToken;
    private final int dailyLimit;
    private final int perMinuteLimit;

    public SmsSettings(@Value("${pandora.sms.admin-phone:}") String adminPhone,
                       @Value("${pandora.sms.gateway-token:}") String gatewayToken,
                       @Value("${pandora.sms.daily-limit:20}") int dailyLimit,
                       @Value("${pandora.sms.per-minute-limit:3}") int perMinuteLimit) {
        this.adminPhone = adminPhone == null ? "" : adminPhone.trim();
        this.gatewayToken = gatewayToken == null ? "" : gatewayToken.trim();
        this.dailyLimit = Math.max(1, dailyLimit);
        this.perMinuteLimit = Math.max(1, perMinuteLimit);
    }

    public boolean adminConfigured() {
        return !adminPhone.isEmpty();
    }

    public String adminPhone() {
        return adminPhone;
    }

    public boolean gatewayEnabled() {
        return !gatewayToken.isEmpty();
    }

    public boolean tokenMatches(String candidate) {
        if (candidate == null) return false;
        return MessageDigest.isEqual(gatewayToken.getBytes(StandardCharsets.UTF_8),
                candidate.getBytes(StandardCharsets.UTF_8));
    }

    public int dailyLimit() {
        return dailyLimit;
    }

    public int perMinuteLimit() {
        return perMinuteLimit;
    }

    public static String maskPhone(String phone) {
        if (phone == null || phone.length() < 7) return "***";
        return phone.substring(0, 3) + "****" + phone.substring(phone.length() - 4);
    }
}
