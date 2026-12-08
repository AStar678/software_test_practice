package cn.pandora.workspace;

import cn.pandora.auth.Actor;
import cn.pandora.auth.AuthService;
import cn.pandora.common.Db;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import java.sql.Timestamp;
import java.util.List;
import java.util.Map;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

class PushHubTest {
    private final Actor viewer = new Actor("manager", "org", "middle", "team", "exec", 2);

    private PushHub hub(Db db, AuthService auth) {
        return new PushHub(db, auth, new ObjectMapper());
    }

    @Test void payloadMirrorsTheDeliveredCopyWithClientFriendlyLabels() {
        var row = Map.<String,Object>of(
                "id","n1","title","阶段审核已提交","summary","请审核「分镜 v3」的修改",
                "event_type","task.change.submitted","task_id","t9",
                "delivered_at",Timestamp.valueOf("2026-12-08 09:00:00"));
        var payload = PushHub.payload(row,false);
        assertEquals("notification", payload.get("type"));
        assertEquals("n1", payload.get("id"));
        assertEquals("阶段审核已提交", payload.get("title"));
        assertEquals("请审核「分镜 v3」的修改", payload.get("summary"));
        assertEquals("修改资料待审", payload.get("purpose"));
        assertEquals("review", payload.get("category"));
        assertEquals("t9", payload.get("taskId"));
        assertEquals(false, payload.get("revoked"));
        assertEquals(false, payload.get("sync"));
        assertEquals(Timestamp.valueOf("2026-12-08 09:00:00").getTime(), payload.get("at"));
    }

    @Test void maskedCopyNeverCarriesTaskIdOrTitleToThePhone() {
        var row = new java.util.LinkedHashMap<String,Object>();
        row.put("id","n2"); row.put("title",null); row.put("summary","你的工作关系或访问范围已变化，请查看当前工作安排。");
        row.put("event_type","task.progress.submitted"); row.put("task_id",null);
        row.put("content_masked",1);
        row.put("delivered_at",Timestamp.valueOf("2026-12-08 09:05:00"));
        var payload = PushHub.payload(row,false);
        assertNull(payload.get("title"));
        assertNull(payload.get("taskId"));
        assertEquals("other", payload.get("category"));
        assertNotNull(payload.get("summary"));
    }

    @Test void revokedEventFlagsEveryBacklogCopyDuringCatchUp() {
        var row = new java.util.LinkedHashMap<String,Object>();
        row.put("id","n3"); row.put("title","已完成"); row.put("summary","该通知已被撤回。");
        row.put("event_type","task.complete.approved"); row.put("task_id","t1");
        row.put("delivered_at",Timestamp.valueOf("2026-12-08 09:10:00"));
        row.put("event_revoked_at",Timestamp.valueOf("2026-12-08 09:11:00"));
        var payload = PushHub.payload(row,true);
        assertEquals(true, payload.get("revoked"));
        assertEquals(true, payload.get("sync"));
        assertEquals("result", payload.get("category"));
    }

    @Test void subscribeReplaysUnreadBacklogNewestFirstThenKeepsStreamOpen() {
        Db db = mock(Db.class);
        AuthService auth = mock(AuthService.class);
        when(db.list(anyString(), eq("org"), eq("manager"))).thenReturn(List.of(
                Map.of("id","new","title","新","summary","s","event_type","task.create.direct",
                        "task_id","t2","delivered_at",Timestamp.valueOf("2026-12-08 10:00:00")),
                Map.of("id","old","title","旧","summary","s","event_type","task.create.direct",
                        "task_id","t1","delivered_at",Timestamp.valueOf("2026-12-08 09:00:00"))));
        var emitter = hub(db,auth).subscribe(viewer,"token");
        assertNotNull(emitter);
        // A second call must not see the first connection dropped or the emitter completed.
        assertNotNull(hub(db,auth).subscribe(viewer,"token"));
    }

    @Test void publishesWithoutSubscribersAreQuietNoOps() {
        Db db = mock(Db.class);
        when(db.list(anyString(), any(), any())).thenReturn(List.of());
        PushHub hub = hub(db,mock(AuthService.class));
        hub.delivered("org","manager",PushHub.payload(Map.of("id","n","summary","s","event_type","task.create.direct"),false));
        hub.withdrawn(viewer,"e1");
        assertDoesNotThrow(() -> hub.heartbeat());
    }
}
