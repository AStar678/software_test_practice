package cn.pandora.workspace;

import cn.pandora.auth.*;
import cn.pandora.common.Db;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.SimpleTransactionStatus;
import java.time.*;
import java.util.*;
import java.util.function.Supplier;

import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

class EventsWorkerBatchTest {
    @Test void authorityIsSharedWithinDeliveryBatchAndReloadedForNextTransaction() {
        Db db=mock(Db.class);Access access=mock(Access.class);var workspace=mock(WorkspaceService.class);
        var manager=mock(PlatformTransactionManager.class);
        when(manager.getTransaction(any())).thenAnswer(call->new SimpleTransactionStatus());
        when(db.list("SELECT id FROM organizations ORDER BY id")).thenReturn(List.of(Map.of("id","org")));
        when(db.one("SELECT * FROM organizations WHERE id=? FOR UPDATE","org")).thenReturn(Map.of("timeZone","Asia/Shanghai"));
        when(db.list(startsWith("SELECT * FROM domain_events"),eq("org"))).thenReturn(List.of(
                Map.of("id","one","eventType","task.created","taskId","task","recipientsJson","[\"employee\"]"),
                Map.of("id","two","eventType","task.created","taskId","task","recipientsJson","[\"employee\"]")));
        when(db.find("SELECT * FROM users WHERE organization_id=? AND id=? AND active=1","org","employee"))
                .thenReturn(Map.of("id","employee","role","employee"));
        when(access.actor(anyMap())).thenReturn(new Actor("employee","org","employee",null,null,4));
        when(access.readScope(eq("org"),any())).thenAnswer(call->((Supplier<?>)call.getArgument(1)).get());
        when(workspace.canReadTask(any(),eq("task"),eq(true))).thenReturn(true);
        var worker=new EventsWorker(db,workspace,mock(ExpiryService.class),mock(ReminderService.class),new ObjectMapper(),
                manager,access,Clock.fixed(Instant.parse("2026-12-17T00:00:00Z"),ZoneOffset.UTC),null);
        worker.runOnce();
        verify(access,times(1)).actor(anyMap());
        worker.runOnce();
        verify(access,times(2)).actor(anyMap());
        verify(workspace,times(4)).canReadTask(any(),eq("task"),eq(true));
    }
}
