package cn.pandora.sms;

/**
 * One outbound SMS capability. The administrator console depends on this interface only, so a
 * phone gateway, an Aliyun SMS account or any future provider can be swapped in without touching
 * the console or its audit trail.
 *
 * <p>Implementations must be safe to call repeatedly with the same {@code idempotencyKey}.</p>
 */
public interface SmsSender {
    SmsSendResult send(String organizationId, String recipient, String content,
                       String idempotencyKey, String createdBy);
}
