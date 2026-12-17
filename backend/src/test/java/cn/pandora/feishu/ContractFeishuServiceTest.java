package cn.pandora.feishu;
import cn.pandora.auth.*;
import cn.pandora.common.*;
import cn.pandora.hr.HrAccessService;
import cn.pandora.hr.ReminderConfirmation;
import org.junit.jupiter.api.*;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.SimpleTransactionStatus;
import java.time.*;
import java.util.*;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class ContractFeishuServiceTest {
    static class MemoryDb extends Db {
        List<Map<String,Object>> contracts=new ArrayList<>(),rows=new ArrayList<>();
        Map<String,String> bindings=new HashMap<>();
        List<String> outcomes=new ArrayList<>();
        MemoryDb(){super(null,null);}
        public Map<String,Object> one(String sql,Object...args){return Map.of("id","org","timeZone","Asia/Shanghai");}
        public List<Map<String,Object>> list(String sql,Object...args){
            if(sql.contains("SELECT c.id,c.employee_id"))return contracts;
            if(sql.startsWith("SELECT * FROM feishu_contract_outbox"))return rows;
            return List.of();
        }
        public Map<String,Object> find(String sql,Object...a){
            if(sql.contains("SELECT open_id"))return bindings.containsKey(a[1])?Map.of("openId",bindings.get(a[1])):null;
            if(sql.contains("u.phone"))return Map.of("displayName",a[1],"phone","");
            if(sql.startsWith("SELECT id,status"))return rows.stream().filter(r->Objects.equals(r.get("contractId"),a[1])
                    &&Objects.equals(r.get("recipientEmployeeId"),a[2])&&Objects.equals(r.get("endDate"),a[3])&&Objects.equals(r.get("band"),a[4])).findFirst().orElse(null);
            return null;
        }
        public int update(String sql,Object...a){
            if(sql.startsWith("INSERT INTO feishu_contract_outbox"))rows.add(new HashMap<>(Map.of("id",a[0],"organizationId",a[1],"contractId",a[2],"subjectEmployeeId",a[3],"recipientEmployeeId",a[4],"recipientOpenId",a[5],"endDate",a[6],"band",a[7],"content",a[8],"status","PENDING")));
            if(sql.contains("SET status='SENT'"))outcomes.add("SENT");
            if(sql.contains("SET status='CANCELLED'"))outcomes.add("CANCELLED");
            return 1;
        }
    }
    MemoryDb db;CompanyTree tree;FeishuClient client;HrAccessService access;
    @BeforeEach void setup(){db=new MemoryDb();tree=mock(CompanyTree.class);client=mock(FeishuClient.class);access=mock(HrAccessService.class);
        when(tree.of("org")).thenReturn(new CompanyTree.Tree(Map.of("employee",Map.of("managerId","manager")),List.of(),Set.of(),Set.of(),"manager",true,List.of()));
        db.contracts.add(Map.of("id","contract","employeeId","employee","displayName","测试员工","endDate","2026-12-31","effectiveEndDate","2026-12-16"));
        db.bindings.put("employee","ou_employee");db.bindings.put("manager","ou_manager");
        when(client.send(anyString(),anyString(),anyString())).thenReturn(new FeishuClient.Result(true,false,"om_fake","飞书已接受消息"));
    }
    ContractFeishuService service(boolean enabled){
        var manager=mock(PlatformTransactionManager.class);when(manager.getTransaction(any())).thenReturn(new SimpleTransactionStatus());
        return new ContractFeishuService(db,access,tree,Clock.fixed(Instant.parse("2026-12-08T16:01:00Z"),ZoneOffset.UTC),new FeishuSettings("cli_test","secret","org",enabled),client,manager,mock(ReminderConfirmation.class));
    }
    @Test void bothRolesWithoutPhoneAndNoDuplicate(){var s=service(true);assertEquals(2,s.scanOrganization("org"));assertEquals(0,s.scanOrganization("org"));assertTrue(db.rows.getFirst().get("content").toString().contains("剩余：7天"));}
    @Test void unboundEmployeeDoesNotBlockManager(){db.bindings.remove("employee");assertEquals(1,service(true).scanOrganization("org"));assertEquals("manager",db.rows.getFirst().get("recipientEmployeeId"));}
    @Test void disablingChannelKeepsSmsIndependent(){assertEquals(0,service(false).scanOrganization("org"));assertEquals(0,service(true).scanOrganization("other"));verifyNoInteractions(client);}
    @Test void changedBindingCancelsBeforeSend(){var s=service(true);s.scanOrganization("org");db.bindings.put("employee","ou_rebound");s.dispatch();assertEquals(List.of("CANCELLED","SENT"),db.outcomes);verify(client,never()).send(anyString(),eq("ou_employee"),anyString());}
    @Test void renewalOrOffboardingCancelsQueued(){var s=service(true);s.scanOrganization("org");db.contracts.clear();s.dispatch();assertEquals(List.of("CANCELLED","CANCELLED"),db.outcomes);verifyNoInteractions(client);}
    @Test void acceptanceStoresSent(){var s=service(true);s.scanOrganization("org");s.dispatch();assertEquals(List.of("SENT","SENT"),db.outcomes);verify(client,times(2)).send(anyString(),anyString(),anyString());}
    @Test void permissionCheckPrecedesMutation(){doThrow(new ApiException(403,"HR_ACCESS_REQUIRED","denied")).when(access).require(any());assertThrows(ApiException.class,()->service(true).bind(new Actor("u","org","employee",null,null,4),"employee","ou_employee"));assertTrue(db.rows.isEmpty());}
}
