package cn.pandora.sms;

import cn.pandora.common.Db;
import org.springframework.stereotype.Component;

import java.util.List;
import java.util.Map;

import static cn.pandora.common.Db.n;

/**
 * The outbox is the contract between the console and the phone gateway. A message is written once,
 * claimed at most once at a time, and acknowledged with a real outcome.
 */
@Component
public class SmsOutboxRepository {
    private static final int MAX_ATTEMPTS = 3;

    private final Db db;

    public SmsOutboxRepository(Db db) {
        this.db = db;
    }

    public Map<String, Object> findByIdempotencyKey(String organizationId, String key) {
        return db.find("SELECT * FROM sms_outbox WHERE organization_id=? AND idempotency_key=?",
                organizationId, key);
    }

    public void enqueue(String id, String organizationId, String recipient, String content,
                        String idempotencyKey, String createdBy) {
        db.update("INSERT INTO sms_outbox(id,organization_id,recipient,content,status,idempotency_key,created_by) "
                        + "VALUES(?,?,?,?,'PENDING',?,?)",
                id, organizationId, recipient, content, idempotencyKey, createdBy);
    }

    /** Give up on rows whose gateway died mid-send, so a single crash cannot stall the queue. */
    public int reclaimStale() {
        return db.update("UPDATE sms_outbox SET status='PENDING', claimed_at=NULL "
                + "WHERE status='SENDING' AND claimed_at < DATE_SUB(NOW(6), INTERVAL 2 MINUTE)");
    }

    public List<Map<String, Object>> pending(int limit) {
        return db.list("SELECT id,recipient,content FROM sms_outbox WHERE status='PENDING' "
                + "ORDER BY created_at LIMIT ?", limit);
    }

    /** Compare-and-set claim: exactly one caller can win a row. */
    public boolean claim(String id) {
        return db.update("UPDATE sms_outbox SET status='SENDING', claimed_at=NOW(6), attempts=attempts+1 "
                + "WHERE id=? AND status='PENDING'", id) == 1;
    }

    public void markSent(String id, int resultCode, String detail) {
        db.update("UPDATE sms_outbox SET status='SENT', result_code=?, result_detail=?, sent_at=NOW(6) "
                + "WHERE id=? AND status='SENDING'", resultCode, detail, id);
    }

    /** A failed attempt returns to the queue until MAX_ATTEMPTS is exhausted. */
    public void markFailed(String id, int resultCode, String detail) {
        db.update("UPDATE sms_outbox SET status=IF(attempts>=? OR ?=-100,'FAILED','PENDING'), result_code=?, "
                        + "result_detail=?, claimed_at=NULL, sent_at=IF(attempts>=?,NOW(6),NULL) "
                        + "WHERE id=? AND status='SENDING'",
                MAX_ATTEMPTS, resultCode, resultCode, detail, MAX_ATTEMPTS, id);
    }

    public int countToday(String organizationId) {
        var row = db.find("SELECT COUNT(*) AS c FROM sms_outbox "
                + "WHERE organization_id=? AND created_at >= CURDATE()", organizationId);
        return row == null ? 0 : (int) n(row, "c");
    }

    public int countLastMinute(String organizationId) {
        var row = db.find("SELECT COUNT(*) AS c FROM sms_outbox "
                + "WHERE organization_id=? AND created_at >= DATE_SUB(NOW(6), INTERVAL 1 MINUTE)", organizationId);
        return row == null ? 0 : (int) n(row, "c");
    }

    public List<Map<String, Object>> recent(String organizationId, int limit) {
        return db.list("SELECT id,recipient,status,result_detail,created_at,sent_at FROM sms_outbox "
                + "WHERE organization_id=? ORDER BY created_at DESC LIMIT ?", organizationId, limit);
    }
}
