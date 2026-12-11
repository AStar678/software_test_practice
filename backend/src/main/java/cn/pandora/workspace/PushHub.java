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
import java.time.Instant;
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
    private final WorkspaceService workspace;
    /** organization -> employeeId -> live device connections; empty levels are removed on disconnect. */
    private final Map<String, Map<String, Set<Box>>> subscribers = new ConcurrentHashMap<>();

    public PushHub(Db db, AuthService auth, ObjectMapper mapper, WorkspaceService workspace) {
        this.db=db;this.auth=auth;this.mapper=mapper;this.workspace=workspace;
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
            for (var notice : workspace.notificationPushBacklog(a, SYNC_LIMIT)) {
                sendFrame(emitter, "notification", mapper.writeValueAsString(payload(notice, true)));
            }
        } catch (IOException | RuntimeException broken) {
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
    public void delivered(String org, String employeeId, String notificationId) {
        afterCommit(() -> {
            if (!hasSubscribers(org, employeeId)) return;
            try {
                var notice = workspace.notificationForPush(org, employeeId, notificationId);
                if (notice != null) send(org, employeeId, "notification", payload(notice, false));
            } catch (RuntimeException failure) {
                log.warn("Could not prepare notification {} for push", notificationId, failure);
            }
        });
    }

    private synchronized boolean hasSubscribers(String org, String employeeId) {
        return subscribers.getOrDefault(org, Map.of()).containsKey(employeeId);
    }

    /** Announces an event-level withdrawal to every affected recipient, after the write commits. */
    public void withdrawn(Actor a, String eventId) {
        afterCommit(() -> {
            Map<String, List<String>> copies = new LinkedHashMap<>();
            for (var row : db.list("SELECT recipient_id,id FROM notifications WHERE organization_id=? AND event_id=?",
                    a.organizationId(), eventId)) {
                String recipient = s(row, "recipientId");
                if (recipient == null) { log.warn("Push withdraw {}: notification row without recipient", eventId); continue; }
                copies.computeIfAbsent(recipient, k -> new ArrayList<>()).add(s(row, "id"));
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
        for (Box box : List.copyOf(boxes)) {
            try {
                sendFrame(box.emitter(), eventName, json);
            } catch (Exception dead) {
                remove(org, employeeId, box);
                try { box.emitter().complete(); } catch (Exception ignored) {}
            }
        }
    }

    private static void sendFrame(SseEmitter emitter, String eventName, String json) throws IOException {
        emitter.send(SseEmitter.event().name(eventName).data(json, MediaType.APPLICATION_JSON));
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

    /** Wire fields taken from the recipient's current notification view. */
    static Map<String, Object> payload(Map<String, Object> notice, boolean sync) {
        Map<String, Object> payload = new LinkedHashMap<>();
        payload.put("type", "notification");
        boolean revoked = Boolean.TRUE.equals(notice.get("revoked"));
        for (String field : List.of("id","title","summary","purpose","category","taskId")) {
            payload.put(field, notice.get(field));
        }
        if (revoked) {
            payload.put("title", null);
            payload.put("summary", "该通知已被撤回。");
            payload.put("taskId", null);
        }
        payload.put("revoked", revoked);
        String deliveredAt = s(notice, "deliveredAt");
        payload.put("at", deliveredAt == null ? System.currentTimeMillis() : Instant.parse(deliveredAt).toEpochMilli());
        payload.put("sync", sync);
        return payload;
    }
}
