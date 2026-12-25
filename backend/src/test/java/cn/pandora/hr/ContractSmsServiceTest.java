package cn.pandora.hr;
import cn.pandora.auth.*;
import cn.pandora.common.Db;
import cn.pandora.sms.*;
import org.junit.jupiter.api.Test;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.SimpleTransactionStatus;
import java.time.*;
import java.util.*;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class ContractSmsServiceTest {
    static class MemoryDb extends Db {
        List<Map<String,Object>> contracts=new ArrayList<>();
        Map<String,Map<String,Object>> people=new HashMap<>();
        Set<String> ledger=new HashSet<>();
        boolean pending, cancelled;
        MemoryDb(){super(null,null);}
        public Map<String,Object> one(String sql,Object...args){return Map.of("id","org","timeZone","Asia/Shanghai");}
        public List<Map<String,Object>> list(String sql,Object...args){
            if (pending && sql.contains("SELECT DISTINCT o.organization_id")) return List.of(Map.of("id","org"));
            if (pending && sql.contains("SELECT o.id,o.recipient")) return List.of(Map.of("id","queued",
                    "recipient","13800000001","employeeId","employee","contractId","contract","endDate","2026-12-16"));
            return sql.contains("SELECT c.id,c.employee_id")?contracts:List.of();}
        public Map<String,Object> find(String sql,Object...a){
            if(sql.contains("hr_contract_alerts"))return ledger.contains(Arrays.toString(a))?Map.of("ok",1):null;
            if(sql.contains("u.phone"))return people.get(a[1]);
            return null;
        }
        public int update(String sql,Object...a){if(sql.startsWith("UPDATE sms_outbox")) cancelled=true; if(sql.startsWith("INSERT INTO hr_contract_alerts"))ledger.add(Arrays.toString(Arrays.copyOf(a,5)));return 1;}
    }
    final MemoryDb db=new MemoryDb();
    final CompanyTree tree=mock(CompanyTree.class);
    final SmsOutboxRepository outbox=mock(SmsOutboxRepository.class);
    ContractSmsService service(boolean enabled,String allowed){
        when(tree.of("org")).thenReturn(new CompanyTree.Tree(Map.of("employee",Map.of("managerId","manager")),List.of(),Set.of(),Set.of(),"manager",true,List.of()));
        PlatformTransactionManager manager=mock(PlatformTransactionManager.class);
        when(manager.getTransaction(any())).thenReturn(new SimpleTransactionStatus());
        return new ContractSmsService(db,tree,mock(HrAccessService.class),new SmsSettings("","secret",20,3),outbox,
                Clock.fixed(Instant.parse("2026-12-08T16:01:00Z"),ZoneOffset.UTC),manager,mock(ReminderConfirmation.class),enabled,allowed);
    }
    void fixture(){
        db.contracts.add(Map.of("id","contract","employeeId","employee","displayName","测试员工","endDate","2026-12-31","effectiveEndDate","2026-12-16"));
        db.people.put("employee",Map.of("displayName","测试员工","phone","13800000001"));
        db.people.put("manager",Map.of("displayName","测试上级","phone","13800000002"));
    }
    @Test void queuedReminderRechecksEligibilityBeforeSending(){
        fixture();
        db.pending=true;
        var service=service(true,"");
        service.cancelObsoleteQueued();
        assertFalse(db.cancelled);
        db.contracts.clear();
        service.cancelObsoleteQueued();
        assertTrue(db.cancelled);
        verifyNoInteractions(outbox);
    }
    @Test void bandsCoverBoundaries(){
        assertEquals(-1,ContractSmsService.band(-1));assertEquals(-1,ContractSmsService.band(31));
        assertEquals(1,ContractSmsService.band(0));assertEquals(1,ContractSmsService.band(1));
        assertEquals(7,ContractSmsService.band(2));assertEquals(7,ContractSmsService.band(7));
        assertEquals(30,ContractSmsService.band(8));assertEquals(30,ContractSmsService.band(30));
    }
    @Test void bothRecipientsAndRepeatedScanDeduplicates(){
        fixture();var service=service(true,"");
        assertEquals(2,service.scanOrganization("org"));assertEquals(0,service.scanOrganization("org"));
        verify(outbox,times(2)).enqueue(anyString(),eq("org"),anyString(),contains("剩余7天"),anyString(),isNull());
    }
    @Test void allowlistExcludesUnconfirmedManager(){
        fixture();assertEquals(1,service(true,"13800000001").scanOrganization("org"));
        verify(outbox).enqueue(anyString(),eq("org"),eq("13800000001"),anyString(),anyString(),isNull());
    }
    @Test void missingNumberDoesNotConsumeLedger(){
        fixture();db.people.put("employee",Map.of("displayName","员工","phone",""));
        var service=service(true,"");assertEquals(1,service.scanOrganization("org"));
        db.people.put("employee",Map.of("displayName","员工","loginPhone","13800000001"));
        assertEquals(1,service.scanOrganization("org"));
    }
    @Test void disabledDoesNotWrite(){fixture();assertEquals(0,service(false,"").scanOrganization("org"));verifyNoInteractions(outbox);}
    @Test void dailyLimitDefersInsteadOfDropping(){
        fixture();when(outbox.countToday("org")).thenReturn(20);
        var service=service(true,"");assertEquals(0,service.scanOrganization("org"));assertTrue(db.ledger.isEmpty());
        when(outbox.countToday("org")).thenReturn(19);assertEquals(1,service.scanOrganization("org"));
    }
    @Test void changedEndDateGetsNewReminder(){fixture();var service=service(true,"");assertEquals(2,service.scanOrganization("org"));
        db.contracts.set(0,Map.of("id","contract","employeeId","employee","displayName","测试员工","endDate","2026-12-31","effectiveEndDate","2026-12-15"));
        assertEquals(2,service.scanOrganization("org"));}
    @Test void invalidOrganizationDoesNotSend(){fixture();var service=service(true,"");
        when(tree.of("org")).thenReturn(new CompanyTree.Tree(Map.of(),List.of(),Set.of(),Set.of(),null,false,List.of("invalid")));
        assertEquals(0,service.scanOrganization("org"));verify(outbox,never()).enqueue(anyString(),anyString(),anyString(),anyString(),anyString(),any());}
}
