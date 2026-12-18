package cn.pandora.common;

import cn.pandora.admin.OrganizationConstraints;
import cn.pandora.auth.Actor;
import cn.pandora.auth.AuthService;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class IndependentWriteBoundaryTest {
    @Test void crossObjectAndAuthorityCommandsCannotOptIntoActorOnlySerialization() {
        Db db=mock(Db.class);
        var writes=new Writes(db,new TransactionTemplate(mock(PlatformTransactionManager.class)),
                new ObjectMapper(),mock(AuthService.class),mock(OrganizationConstraints.class));
        var actor=new Actor("employee","org","employee",null,null,4);
        for(String scope:List.of("PATCH /tasks/task","POST /admin/employees","POST /organization-plans",
                "POST /hr/contracts","PATCH /daily-items/id/other","DELETE /daily-items/"))
            assertThrows(IllegalArgumentException.class,()->writes.runIndependent(actor,"valid-key",scope,Map.of(),null,Map::of));
        verifyNoInteractions(db);
    }
}
