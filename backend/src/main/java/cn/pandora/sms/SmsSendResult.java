package cn.pandora.sms;

/**
 * Outcome of handing a message to a sender. {@code status} is the outbox state at the moment of the
 * call: {@code PENDING} means queued, {@code SENT} means a provider accepted it synchronously.
 */
public record SmsSendResult(String id, String status, String detail) {
    public static SmsSendResult queued(String id) {
        return new SmsSendResult(id, "PENDING", "已进入发送队列");
    }
}
