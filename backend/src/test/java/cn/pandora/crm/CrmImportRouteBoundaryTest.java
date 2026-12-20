package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.auth.AuthFilter;
import cn.pandora.auth.AuthService;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;

import java.time.Clock;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.*;

class CrmImportRouteBoundaryTest {
    private final Actor admin = new Actor("admin", "company", "admin", null, null, 0);
    private final Actor employee = new Actor("employee", "company", "employee", null, null, 0);

    private int filteredStatus(Actor actor, String method, String path) throws Exception {
        AuthService auth = mock(AuthService.class);
        when(auth.authenticate(anyString())).thenReturn(actor);
        var filter = new AuthFilter(auth, new ObjectMapper());
        var request = new MockHttpServletRequest(method, path);
        request.addHeader("Authorization", "Bearer test-session");
        var response = new MockHttpServletResponse();
        AtomicBoolean reached = new AtomicBoolean();
        filter.doFilter(request, response, (req, res) -> reached.set(true));
        return reached.get() ? 200 : response.getStatus();
    }

    @Test
    void administratorCanReachOnlyDedicatedImportRoute() throws Exception {
        assertEquals(200, filteredStatus(admin, "POST", "/api/v1/admin/crm/imports"));
        assertEquals(403, filteredStatus(admin, "GET", "/api/v1/crm/customers"));
        assertEquals(403, filteredStatus(admin, "PUT", "/api/v1/crm/grants"));
        assertEquals(403, filteredStatus(admin, "POST", "/api/v1/crm/pc-imports"));
        assertEquals(403, filteredStatus(employee, "POST", "/api/v1/admin/crm/imports"));
        Actor founder = new Actor("founder", "company", "founder", null, null, 0);
        assertEquals(403, filteredStatus(founder, "POST", "/api/v1/admin/crm/imports"));
    }

    @Test
    void ordinaryEmployeeCannotUseFounderPcImport() throws Exception {
        Db db = mock(Db.class);
        CrmPermissions permissions = new CrmPermissions(db, mock(CrmCatalog.class), Clock.systemUTC());
        assertThrows(ApiException.class, () -> permissions.requireImportOperator(employee));
        Actor founder = new Actor("founder", "company", "founder", null, null, 0);
        assertThrows(ApiException.class, () -> permissions.requireImportOperator(founder));
        assertDoesNotThrow(() -> permissions.requireImportOperator(admin));
    }
}
