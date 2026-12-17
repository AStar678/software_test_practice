package cn.pandora.hr;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.SimpleTransactionStatus;

import java.time.*;
import java.util.*;
import java.util.concurrent.atomic.AtomicInteger;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

class ReminderConfirmationTest {
    static class MemoryDb extends Db {
        final Map<String,Map<String,Object>> confirmations=new HashMap<>();
        MemoryDb(){super(null,new ObjectMapper());}
        @Override public int update(String sql,Object...a){
            if(sql.startsWith("INSERT INTO hr_reminder_confirmations")){
                var row=new HashMap<String,Object>();
                row.put("organizationId",a[1]);row.put("actorId",a[2]);row.put("channel",a[3]);
                row.put("candidateHash",a[4]);row.put("expiresAt",a[5]);confirmations.put((String)a[0],row);
            }
            if(sql.startsWith("UPDATE hr_reminder_confirmations"))confirmations.get(a[1]).put("queued",a[0]);
            return 1;
        }
        @Override public Map<String,Object> find(String sql,Object...a){return confirmations.get(a[0]);}
        @Override public Map<String,Object> one(String sql,Object...a){return Map.of("id",a[0]);}
    }
    private final MemoryDb db=new MemoryDb();
    private final Clock clock=Clock.fixed(Instant.parse("2026-12-16T00:00:00Z"),ZoneOffset.UTC);
    private final Actor actor=new Actor("hr","org","employee",null,null,4);
    private ReminderConfirmation service(){
        var manager=mock(PlatformTransactionManager.class);
        when(manager.getTransaction(any())).thenReturn(new SimpleTransactionStatus());
        return new ReminderConfirmation(db,clock,manager);
    }
    private List<Map<String,Object>> candidates(String phone){return List.of(Map.of(
            "contractId","contract","recipientId","employee","endDate","2026-12-31",
            "band",30,"phone",phone,"reason","ready"));}
    @Test void previewIsReadOnlyAndCancelDoesNotEnqueue(){
        var service=service();var preview=service.preview(actor,"sms",candidates("13800000001"));
        assertEquals(1L,preview.get("ready"));assertNull(db.confirmations.get(preview.get("confirmationId")).get("queued"));
    }
    @Test void changedTargetNeedsNewReview(){
        var service=service();String id=(String)service.preview(actor,"sms",candidates("13800000001")).get("confirmationId");
        AtomicInteger writes=new AtomicInteger();
        var error=assertThrows(ApiException.class,()->service.confirm(actor,"sms",id,()->candidates("13800000002"),items->writes.incrementAndGet()));
        assertEquals("REMINDER_REVIEW_REQUIRED",error.code);assertEquals(0,writes.get());
    }
    @Test void retryReturnsOriginalCountWithoutSecondEnqueue(){
        var service=service();String id=(String)service.preview(actor,"sms",candidates("13800000001")).get("confirmationId");
        AtomicInteger writes=new AtomicInteger();
        assertEquals(1,service.confirm(actor,"sms",id,()->candidates("13800000001"),items->writes.incrementAndGet()).get("queued"));
        assertEquals(true,service.confirm(actor,"sms",id,()->candidates("13800000001"),items->writes.incrementAndGet()).get("replayed"));
        assertEquals(1,writes.get());
    }
    @Test void missingOrCrossAccountTokenCannotEnqueue(){
        var service=service();String id=(String)service.preview(actor,"sms",candidates("13800000001")).get("confirmationId");
        assertThrows(ApiException.class,()->service.confirm(actor,"sms",null,()->candidates("13800000001"),items->1));
        var other=new Actor("other","org","employee",null,null,4);
        assertThrows(ApiException.class,()->service.confirm(other,"sms",id,()->candidates("13800000001"),items->1));
    }
    @Test void schedulerRaceReportsZeroQueued(){
        var service=service();String id=(String)service.preview(actor,"sms",candidates("13800000001")).get("confirmationId");
        assertEquals(0,service.confirm(actor,"sms",id,()->candidates("13800000001"),items->0).get("queued"));
    }
    @Test void channelAndExpiryAreBoundToReview(){
        var service=service();String id=(String)service.preview(actor,"sms",candidates("13800000001")).get("confirmationId");
        assertThrows(ApiException.class,()->service.confirm(actor,"feishu",id,()->candidates("13800000001"),items->1));
        var manager=mock(PlatformTransactionManager.class);
        when(manager.getTransaction(any())).thenReturn(new SimpleTransactionStatus());
        var later=new ReminderConfirmation(db,Clock.offset(clock,Duration.ofMinutes(6)),manager);
        assertThrows(ApiException.class,()->later.confirm(actor,"sms",id,()->candidates("13800000001"),items->1));
    }
}
