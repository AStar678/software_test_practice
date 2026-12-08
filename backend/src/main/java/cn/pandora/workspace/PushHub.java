package cn.pandora.workspace;

import cn.pandora.auth.Actor;
import cn.pandora.auth.AuthService;
import cn.pandora.common.Db;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.MediaType;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.servlet.mvc.method.annotation.SseEmitter;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.sql.Timestamp;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;

import static cn.pandora.common.Db.s;

/**
 * In-process SSE hub that streams delivered notifications to the Android push client.
 *
 * One emitter per live device connection, keyed by organization and employee. The stream is
 * authenticated by the same Bearer session as every other /api/v1 request; the hub re-validates the
 * session on every heartbeat so a logout or expiry closes the stream instead of silently leaking it.
 *
 * Delivery of a push never happens from inside a write transaction: when a publisher runs inside one
 * (the local event worker), the send is deferred to after-commit, so a rolled-back scan can never
 * announce a notification that does not exist.
 */
@Component
public class PushHub {
    private static final Logger log = LoggerFactory.getLogger(PushHub.class);
    /** Comment frames every 15s: keep NAT/proxy paths warm and detect dead connections fast. */
    private static final long HEARTBEAT_MS = 15_000;
    /** Unread backlog replayed when a device (re)connects, newest first. */
    private static final int SYNC_LIMIT = 25;

    private record Box(SseEmitter emitter, String token) {}

    private final Db db;
    private final AuthService auth;
    private final ObjectMapper mapper;
    /** organization -> employeeId -> live device connections; empty levels are removed on disconnect. */
    private final Map<String, Map<String, Set<Box>>> subscribers = new ConcurrentHashMap<>();

    public PushHub(Db db, AuthService auth, ObjectMapper mapper) {
        this.db=db;this.auth=auth;this.mapper=mapper;
    }

    /**
     * Opens the stream for one authenticated employee. The caller has already passed AuthFilter; the
     * token is kept only to re-validate on heartbeats. The first burst replays the current unread
     * backlog so a device coming back online learns what it missed while disconnected (each copy is
     * deduplicated on the device by its notification id).
     */
    public synchronized SseEmitter subscribe(Actor a, String token) {
        SseEmitter emitter = new SseEmitter(0L);
        Box box = new Box(emitter, token);
        subscribers.computeIfAbsent(a.organizationId(), k -> new LinkedHashMap<>())
                .computeIfAbsent(a.id(), k -> Collections.synchronizedSet(new LinkedHashSet<>()))
                .add(box);
        Runnable drop = () -> remove(a.organizationId(), a.id(), box);
        emitter.onCompletion(drop);
        emitter.onTimeout(drop);
        emitter.onError(error -> drop.run());
        try {
            emitter.send(SseEmitter.event().comment("connected"));
            List<Map<String, Object>> backlog = new ArrayList<>();
            for (var row : db.list("""
                    SELECT n.*, e.revoked_at AS event_revoked_at FROM notifications n
                    LEFT JOIN domain_events e ON e.organization_id=n.organization_id AND e.id=n.event_id
                    WHERE n.organization_id=? AND n.recipient_id=? AND n.hidden_at IS NULL
                    AND n.read_at IS NULL AND n.expires_at>UTC_TIMESTAMP(6)
                    ORDER BY n.delivered_at DESC LIMIT %d""".formatted(SYNC_LIMIT),
                    a.organizationId(), a.id()))
                backlog.add(payload(row, true));
            for (Map<String, Object> payload : backlog) send(a.organizationId(), a.id(), "notification", payload);
        } catch (IOException | IllegalStateException broken) {
            drop.run();
            try { emitter.completeWithError(broken); } catch (Exception ignored) {}
        }
        return emitter;
    }

    @Scheduled(fixedDelay = HEARTBEAT_MS)
    public synchronized void heartbeat() {
        long now = System.currentTimeMillis();
        for (var orgEntry : List.copyOf(subscribers.entrySet())) {
            for (var userEntry : List.copyOf(orgEntry.getValue().entrySet())) {
                for (Box box : List.copyOf(userEntry.getValue())) {
                    try {
                        auth.authenticate(box.token()); // logged out or expired -> close this stream
                        box.emitter().send(SseEmitter.event().comment("ping " + now));
                    } catch (Exception dead) {
                        remove(orgEntry.getKey(), userEntry.getKey(), box);
                        try { box.emitter().complete(); } catch (Exception ignored) {}
                    }
                }
            }
        }
    }

    /**
     * Announces a freshly delivered notification. Called from the worker inside the organization
     * transaction, so the actual SSE write is deferred until that transaction commits.
     */
    public void delivered(String org, String employeeId, Map<String, Object> payload) {
        afterCommit(() -> send(org, employeeId, "notification", payload));
    }

    /** Announces an event-level withdrawal to every affected recipient, after the write commits. */
    public void withdrawn(Actor a, String eventId) {
        afterCommit(() -> {
            Map<String, List<String>> copies = new LinkedHashMap<>();
            for (var row : db.list("SELECT recipient_id,id FROM notifications WHERE organization_id=? AND event_id=?",
                    a.organizationId(), eventId)) {
                Object recipient = val(row, "recipient_id");
                if (recipient == null) { log.warn("Push withdraw {}: notification row without recipient", eventId); continue; }
                copies.computeIfAbsent(recipient.toString(), k -> new ArrayList<>()).add(s(row, "id"));
            }
            log.info("Push withdraw {}: {} recipient(s) in org {}", eventId, copies.size(), a.organizationId());
            for (var entry : copies.entrySet()) {
                Map<String, Object> payload = new LinkedHashMap<>();
                payload.put("type", "revoked");
                payload.put("eventId", eventId);
                payload.put("ids", entry.getValue());
                payload.put("at", System.currentTimeMillis());
                send(a.organizationId(), entry.getKey(), "revoked", payload);
            }
        });
    }

    private void afterCommit(Runnable send) {
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override public void afterCommit() { send.run(); }
                @Override public void afterCompletion(int status) {
                    if (status != TransactionSynchronization.STATUS_COMMITTED) log.debug("Push skipped, transaction status {}", status);
                }
            });
        } else send.run();
    }

    private synchronized void send(String org, String employeeId, String eventName, Map<String, Object> payload) {
        Set<Box> boxes = subscribers.getOrDefault(org, Map.of()).get(employeeId);
        if (boxes == null || boxes.isEmpty()) {
            if ("revoked".equals(eventName)) log.info("Push revoked frame dropped: no live box for org {} user {}", org, employeeId);
            return;
        }
        String json;
        try { json = mapper.writeValueAsString(payload); }
        catch (Exception invalid) { log.warn("Push payload not serializable: {}", invalid.getClass().getSimpleName()); return; }
        byte[] utf8 = json.getBytes(StandardCharsets.UTF_8);
        for (Box box : List.copyOf(boxes)) {
            try {
                box.emitter().send(SseEmitter.event().name(eventName)
                        .data(new String(utf8, StandardCharsets.UTF_8), MediaType.APPLICATION_JSON));
            } catch (Exception dead) {
                remove(org, employeeId, box);
                try { box.emitter().complete(); } catch (Exception ignored) {}
            }
        }
    }

    private synchronized void remove(String org, String employeeId, Box box) {
        Map<String, Set<Box>> users = subscribers.get(org);
        if (users == null) return;
        Set<Box> boxes = users.get(employeeId);
        if (boxes != null) {
            boxes.remove(box);
            if (boxes.isEmpty()) users.remove(employeeId);
        }
        if (users.isEmpty()) subscribers.remove(org);
    }

    /** Wire payload of one stored notification row, shared by live delivery and reconnect catch-up. */
    public static Map<String, Object> payload(Map<String, Object> row, boolean sync) {
        String eventType = str(row, "event_type");
        Map<String, Object> payload = new LinkedHashMap<>();
        payload.put("type", "notification");
        payload.put("id", str(row, "id"));
        String title = str(row, "title");
        payload.put("title", title.isEmpty() ? null : title);
        payload.put("summary", str(row, "summary"));
        payload.put("purpose", WorkspaceService.notificationPurpose(eventType));
        // A pending review request is the one category worth flagging even before the client can
        // recompute canReview against current authority: every *.submitted copy targets a reviewer.
        // A masked copy is a generic notice and must never take the urgent path.
        Object masked = val(row, "content_masked");
        boolean generic = masked instanceof Boolean b && b || masked instanceof Number n && n.intValue() == 1;
        payload.put("category", generic ? "other"
                : eventType.endsWith(".submitted") ? "review"
                : WorkspaceService.notificationCategory(Map.of("eventType", eventType)));
        String taskId = str(row, "task_id");
        payload.put("taskId", taskId.isEmpty() ? null : taskId);
        payload.put("revoked", val(row, "event_revoked_at") != null);
        Object delivered = val(row, "delivered_at");
        payload.put("at", delivered instanceof Timestamp time ? time.getTime() : System.currentTimeMillis());
        payload.put("sync", sync);
        return payload;
    }

    /**
     * Db's row mapper camelizes column labels (recipient_id -> recipientId) while the event worker
     * hand-builds snake_case copy maps; read either spelling so live and replayed frames stay identical.
     */
    private static Object val(Map<String, Object> row, String snake) {
        Object direct = row.get(snake);
        if (direct != null) return direct;
        StringBuilder camel = new StringBuilder(); boolean upper = false;
        for (char c : snake.toCharArray()) {
            if (c == '_') upper = true;
            else { camel.append(upper ? Character.toUpperCase(c) : c); upper = false; }
        }
        return row.get(camel.toString());
    }

    private static String str(Map<String, Object> row, String key) {
        Object value = val(row, key);
        return value == null ? "" : value.toString();
    }
}
