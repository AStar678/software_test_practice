package cn.pandora.smsgateway;

/** One queued message as returned by the backend. */
public final class SmsTask {
    public final String id;
    public final String phone;
    public final String content;

    public SmsTask(String id, String phone, String content) {
        this.id = id;
        this.phone = phone;
        this.content = content;
    }
}
