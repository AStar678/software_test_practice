package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import org.junit.jupiter.api.Test;

import java.time.Clock;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

class CrmChapterOnePermissionsTest {
    private final Db db = mock(Db.class);
    private final CrmPermissions permissions = new CrmPermissions(db, mock(CrmCatalog.class), Clock.systemUTC());
    private final Actor employee = new Actor("employee", "company", "employee", null, null, 0);

    @Test
    void legacyWriteAndReportGrantsCannotAuthorizeEmployee() {
        when(db.find(anyString(), any(Object[].class))).thenReturn(Map.of("id", "legacy"));
        assertFalse(permissions.canCollection(employee, "customer", CrmPermissions.PROFILE, "", CrmPermissions.CREATE));
        assertFalse(permissions.canCollection(employee, "customer", CrmPermissions.CONTACT, "", CrmPermissions.DELETE));
        assertFalse(permissions.canCollection(employee, "customer", CrmPermissions.SOURCE, "store", CrmPermissions.UPDATE));
        assertFalse(permissions.reportAllowed(employee));
        assertThrows(ApiException.class, () -> permissions.requireFieldWrite(employee, "customer",
                CrmPermissions.PROFILE, "", "remarks", false));
        assertThrows(ApiException.class, () -> permissions.requireTaskLinkAdd(employee, "customer"));
    }

    @Test
    void followUpReadAndCreateAreIndependentActions() {
        when(db.find(anyString(), any(Object[].class))).thenAnswer(invocation -> {
            String sql = invocation.getArgument(0);
            Object[] args = invocation.getArguments();
            if (sql.contains("SELECT founder_employee_id")) return null;
            return "create".equals(args[6]) ? Map.of("id", "grant") : null;
        });
        assertTrue(permissions.canCollection(employee, "customer", CrmPermissions.FOLLOW_UP, "", CrmPermissions.CREATE));
        assertFalse(permissions.canCollection(employee, "customer", CrmPermissions.FOLLOW_UP, "", CrmPermissions.READ));
    }
}
