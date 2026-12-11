package cn.pandora.workspace;

import cn.pandora.auth.Actor;
import cn.pandora.auth.AuthService;
import cn.pandora.common.Db;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

class PushHubTest {
    private final Actor viewer = new Actor("manager", "org", "middle", "team", "exec", 2);

    @Test void payloadMirrorsTheDeliveredCopyWithClientFriendlyLabels() {
        var row = Map.<String,Object>of(
                "id","n1","title","阶段审核已提交","summary","请审核「分镜 v3」的修改",
                "purpose","修改资料待审","category","review","taskId","t9",
                "deliveredAt","2026-12-08T09:00:00Z");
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
        assertEquals(Instant.parse("2026-12-08T09:00:00Z").toEpochMilli(), payload.get("at"));
    }

    @Test void maskedCopyNeverCarriesTaskIdOrTitleToThePhone() {
        var row = new java.util.LinkedHashMap<String,Object>();
        row.put("id","n2"); row.put("title",null); row.put("summary","你的工作关系或访问范围已变化，请查看当前工作安排。");
        row.put("category","other"); row.put("taskId",null);
        var payload = PushHub.payload(row,false);
        assertNull(payload.get("title"));
        assertNull(payload.get("taskId"));
        assertEquals("other", payload.get("category"));
        assertNotNull(payload.get("summary"));
    }

    @Test void revokedEventFlagsEveryBacklogCopyDuringCatchUp() {
        var row = new java.util.LinkedHashMap<String,Object>();
        row.put("id","n3"); row.put("title","已完成"); row.put("summary","原摘要");
        row.put("category","result"); row.put("taskId","t1"); row.put("revoked",true);
        var payload = PushHub.payload(row,true);
        assertEquals(true, payload.get("revoked"));
        assertEquals(true, payload.get("sync"));
        assertEquals("result", payload.get("category"));
        assertEquals("该通知已被撤回。", payload.get("summary"));
        assertNull(payload.get("title"));
        assertNull(payload.get("taskId"));
    }

    @Test void subscribeSerializesTheAuthorizedBacklogInOrder() throws Exception {
        WorkspaceService workspace = mock(WorkspaceService.class);
        ObjectMapper mapper = spy(new ObjectMapper());
        var newest = Map.<String,Object>of("id","new","title","新","deliveredAt","2026-12-08T09:00:00Z");
        var oldest = Map.<String,Object>of("id","old","title","旧","deliveredAt","2026-12-08T08:00:00Z");
        when(workspace.notificationPushBacklog(viewer,25)).thenReturn(List.of(newest,oldest));
        var hub = new PushHub(mock(Db.class),mock(AuthService.class),mapper,workspace);
        hub.subscribe(viewer,"token");
        var order = inOrder(mapper);
        order.verify(mapper).writeValueAsString(PushHub.payload(newest,true));
        order.verify(mapper).writeValueAsString(PushHub.payload(oldest,true));
    }

    @Test void liveDeliveryUsesTheCurrentViewAfterCommit() throws Exception {
        WorkspaceService workspace = mock(WorkspaceService.class);
        ObjectMapper mapper = spy(new ObjectMapper());
        var hub = new PushHub(mock(Db.class),mock(AuthService.class),mapper,workspace);
        hub.subscribe(viewer,"token");
        var notice = Map.<String,Object>of("id","n","summary","该评论已删除，正文不再展示。",
                "deliveredAt","2026-12-08T09:00:00Z");
        when(workspace.notificationForPush("org","manager","n")).thenReturn(notice);

        TransactionSynchronizationManager.initSynchronization();
        try {
            hub.delivered("org","manager","n");
            verify(workspace, never()).notificationForPush(anyString(),anyString(),anyString());
            TransactionSynchronizationManager.getSynchronizations().getFirst().afterCommit();
            verify(mapper).writeValueAsString(PushHub.payload(notice,false));
        } finally {
            TransactionSynchronizationManager.clearSynchronization();
        }
    }

    @Test void publishesWithoutSubscribersAreQuietNoOps() {
        Db db = mock(Db.class);
        WorkspaceService workspace = mock(WorkspaceService.class);
        PushHub hub = new PushHub(db,mock(AuthService.class),new ObjectMapper(),workspace);
        hub.delivered("org","manager","n");
        hub.withdrawn(viewer,"e1");
        verifyNoInteractions(workspace);
        assertDoesNotThrow(() -> hub.heartbeat());
    }
}
