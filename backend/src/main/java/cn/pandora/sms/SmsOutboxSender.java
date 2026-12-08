package cn.pandora.sms;

import cn.pandora.common.Db;
import org.springframework.context.annotation.Primary;
import org.springframework.stereotype.Component;

/**
 * Default sender: persist the message and let the phone gateway pick it up. Replacing this bean
 * with a provider-backed implementation is the only change needed to move off the phone gateway.
 */
@Primary
@Component
public class SmsOutboxSender implements SmsSender {
    private final SmsOutboxRepository repository;

    public SmsOutboxSender(SmsOutboxRepository repository) {
        this.repository = repository;
    }

    @Override
    public SmsSendResult send(String organizationId, String recipient, String content,
                              String idempotencyKey, String createdBy) {
        String id = Db.id();
        repository.enqueue(id, organizationId, recipient, content, idempotencyKey, createdBy);
        return SmsSendResult.queued(id);
    }
}
