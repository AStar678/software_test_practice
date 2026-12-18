package cn.pandora.common;

import cn.pandora.auth.Actor;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import java.sql.Timestamp;
import java.time.*;
import java.util.*;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

class EventsDeliveryEligibilityTest {
    @Test void recipientlessEventsKeepHistoryAndCompleteAtomicallyWithoutDeliveryQueue() {
        check(List.of(),true);
    }

    @Test void actualRecipientsRemainPendingForPermissionCheckedWorkerDelivery() {
        check(List.of("recipient"),false);
    }

    private void check(List<String> recipients,boolean complete) {
        Db db=mock(Db.class);var mapper=new ObjectMapper();
        when(db.json(any())).thenAnswer(call->mapper.writeValueAsString(call.getArgument(0)));
        when(db.find("SELECT time_zone FROM organizations WHERE id=?","org")).thenReturn(Map.of("timeZone","Asia/Shanghai"));
        Instant now=Instant.parse("2026-12-17T00:00:00Z");
        new Events(db,Clock.fixed(now,ZoneOffset.UTC)).recordObject(new Actor("employee","org","employee",null,null,4),
                null,"daily_item.created",recipients,Map.of("dailyItemId","item"),null,null,null,null,"daily_item","item");
        var args=ArgumentCaptor.forClass(Object[].class);
        verify(db).update(contains(complete?"'delivered'":"'pending'"),args.capture());
        assertEquals("daily_item.created",args.getValue()[3]);
        assertEquals(complete?"[]":"[\"recipient\"]",args.getValue()[4]);
        assertEquals("daily_item",args.getValue()[13]);assertEquals("item",args.getValue()[14]);
        assertEquals(complete?Timestamp.from(now):null,args.getValue()[15]);
        verify(db).update(startsWith("INSERT INTO audit_logs"),any(Object[].class));
    }
}
