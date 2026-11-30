package cn.pandora.task;

import cn.pandora.auth.Access;
import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import cn.pandora.common.Events;
import cn.pandora.workspace.ExpiryService;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;

import java.time.Clock;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

/** Reopen owner validation distinguishes a departed employee, other unavailable people and admins. */
class TaskReopenAssigneeTest {
    private static final Actor ACTOR = new Actor("employee", "org", "employee", "team", "reviewer", 3);

    private Db db;
    private Access access;
    private TaskService service;

    private void prepare() {
        db = mock(Db.class);
        access = mock(Access.class);
        service = new TaskService(db, access, mock(Events.class), Clock.systemUTC(), mock(ExpiryService.class));
    }

    private String reason(String id, String accountType, Boolean active, Map<String, Object> activeUser) {
        when(db.find("SELECT account_type FROM principals WHERE organization_id=? AND id=?", "org", id))
                .thenReturn(accountType == null ? null : Map.of("accountType", accountType));
        when(db.find("SELECT active FROM users WHERE organization_id=? AND id=?", "org", id))
                .thenReturn(active == null ? null : Map.of("active", active));
        when(access.activeUser(ACTOR, id)).thenReturn(activeUser);
        return ReflectionTestUtils.invokeMethod(service, "ownerUnavailableReason", ACTOR, id);
    }

    @Test
    void reportsDepartedPersonInsteadOfMisreportingAnAdministrator() {
        prepare();
        assertEquals("departed", reason("left", "employee", false, null));
        ApiException error = assertThrows(ApiException.class,
                () -> ReflectionTestUtils.invokeMethod(service, "validateActiveOwners", ACTOR, List.of("left")));
        assertEquals("ASSIGNEE_DEPARTED", error.code);
        assertFalse(error.getMessage().contains("管理员"));
    }

    @Test
    void reportsAdministratorAndUnavailablePeopleSeparately() {
        prepare();
        assertEquals("admin", reason("admin", "admin", true, null));
        assertEquals("unavailable", reason("unplaced", "employee", true, null));
        assertEquals("missing", reason("unknown", null, null, null));

        ApiException admin = assertThrows(ApiException.class,
                () -> ReflectionTestUtils.invokeMethod(service, "validateActiveOwners", ACTOR, List.of("admin")));
        assertEquals("ASSIGNEE_ADMIN", admin.code);
        ApiException unplaced = assertThrows(ApiException.class,
                () -> ReflectionTestUtils.invokeMethod(service, "validateActiveOwners", ACTOR, List.of("unplaced")));
        assertEquals("ASSIGNEE_UNAVAILABLE", unplaced.code);
    }

    @Test
    void acceptsALivePlacedEmployeeAndRechecksOnEveryCall() {
        prepare();
        assertNull(reason("active", "employee", true,
                Map.of("id", "active", "placementType", "employee")));
    }
}
