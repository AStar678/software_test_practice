package cn.pandora.task;

import cn.pandora.auth.Access;
import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import cn.pandora.common.Events;
import cn.pandora.workspace.ExpiryService;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;

import java.util.*;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

class TaskParticipantSummaryTest {
    private static final String TASK = "20000000-0000-0000-0000-000000000001";
    private static final Actor ACTOR = new Actor("employee", "org", "employee", "team", "reviewer", 3);

    @Test
    void summariesContainOnlyNamesAndIdsWithinTheCurrentOrganization() {
        Db db = mock(Db.class);
        when(db.list(startsWith("SELECT id,display_name FROM users"), any(Object[].class))).thenAnswer(call -> {
            Object[] args = (Object[]) call.getRawArguments()[1];
            assertArrayEquals(new Object[]{"org", "employee", "creator"}, args);
            return List.of(Map.of("id", "employee", "displayName", "员工", "username", "private", "managerId", "reviewer"));
        });
        TaskService service = new TaskService(db, mock(Access.class), mock(Events.class), java.time.Clock.systemUTC(), mock(ExpiryService.class));
        List<Map<String, Object>> result = ReflectionTestUtils.invokeMethod(service, "participantSummaries", ACTOR,
                Arrays.asList("employee", "creator", "employee", null, ""));
        assertEquals(List.of(Map.of("id", "employee", "displayName", "员工")), result);
    }

    @Test
    void effectiveTaskDoesNotRevealProposedOwnersWhileFrozen() {
        Db db = mock(Db.class);
        when(db.list(startsWith("SELECT user_id FROM task_version_assignees"), eq("org"), eq("effective")))
                .thenReturn(List.of(Map.of("userId", "employee")));
        when(db.find(startsWith("SELECT * FROM approval_requests"), eq("org"), eq(TASK)))
                .thenReturn(Map.of("id", "request", "status", "pending", "applicantId", "creator", "currentReviewerId", "reviewer", "baseVersionId", "effective", "proposedVersionId", "hidden-proposal"));
        when(db.find("SELECT * FROM users WHERE organization_id=? AND id=?", "org", "employee"))
                .thenReturn(Map.of("id", "employee", "rankLevel", 3, "managerId", "reviewer", "active", true, "role", "employee"));
        when(db.find("SELECT * FROM users WHERE organization_id=? AND id=?", "org", "reviewer"))
                .thenReturn(Map.of("id", "reviewer", "rankLevel", 2, "active", true, "role", "team_head"));
        Set<String> requested = new HashSet<>();
        when(db.list(startsWith("SELECT id,display_name FROM users"), any(Object[].class))).thenAnswer(call -> {
            Object[] args = (Object[]) call.getRawArguments()[1];
            requested.addAll(Arrays.stream(args).map(String::valueOf).toList());
            return List.of(Map.of("id", "employee", "displayName", "员工"), Map.of("id", "creator", "displayName", "创建者"));
        });
        TaskService service = new TaskService(db, mock(Access.class), mock(Events.class), java.time.Clock.systemUTC(), mock(ExpiryService.class));
        Map<String, Object> task = Map.of("id", TASK, "originalCreatorId", "creator", "rowVersion", 4, "executionRound", 1, "dueVersion", 1);
        Map<String, Object> version = Map.of("id", "effective", "createdBy", "creator", "title", "旧有效标题");
        Map<String, Object> result = ReflectionTestUtils.invokeMethod(service, "taskView", ACTOR, task, version, List.of("employee"));
        assertNotNull(result);
        assertEquals(true, result.get("frozen"));
        assertFalse(result.containsKey("pendingRequestId"));
        assertEquals("旧有效标题", result.get("title"));
        assertEquals(2, ((List<?>) result.get("participants")).size());
        // The route projection and the participant list together, but never the hidden proposal.
        assertEquals(Set.of("org", "employee", "creator"), requested);
        assertFalse(requested.contains("hidden-proposal"));
        verify(db, never()).list(contains("task_version_assignees"), eq("org"), eq("hidden-proposal"));
    }

    @Test
    void normalDetailParticipantSummariesIncludeTheCurrentManagerName() {
        Db db = mock(Db.class);
        when(db.list(startsWith("SELECT id,display_name FROM users"), any(Object[].class))).thenAnswer(call -> {
            Object[] args = (Object[]) call.getRawArguments()[1];
            List<String> requested = Arrays.stream(args).map(String::valueOf).toList();
            assertTrue(requested.contains("manager"), requested.toString());
            return List.of(Map.of("id", "employee", "displayName", "员工"),
                    Map.of("id", "creator", "displayName", "创建者"),
                    Map.of("id", "manager", "displayName", "接管理人"));
        });
        Access access = mock(Access.class);
        when(access.businessOwner(anyMap())).thenReturn("manager");
        TaskService service = new TaskService(db, access, mock(Events.class), java.time.Clock.systemUTC(), mock(ExpiryService.class));
        Map<String, Object> task = Map.of("id", TASK, "originalCreatorId", "creator", "rowVersion", 4, "executionRound", 1, "dueVersion", 1);
        Map<String, Object> version = Map.of("id", "effective", "createdBy", "creator", "title", "接管任务");
        Map<String, Object> result = ReflectionTestUtils.invokeMethod(service, "taskView", ACTOR, task, version, List.of("employee"));
        assertNotNull(result);
        assertEquals("manager", result.get("businessOwnerId"));
        List<?> participants = (List<?>) result.get("participants");
        assertTrue(participants.stream().anyMatch(person -> "manager".equals(((Map<?, ?>) person).get("id"))));
        assertTrue(participants.stream().anyMatch(person -> "接管理人".equals(((Map<?, ?>) person).get("displayName"))));
    }

    @Test
    void unauthorizedTaskReadDoesNotFetchParticipantIdentities() {
        Db db = mock(Db.class);
        Access access = mock(Access.class);
        when(access.businessOwner(anyMap())).thenAnswer(call->((Map<?,?>)call.getArgument(0)).get("originalCreatorId"));
        when(db.one("SELECT * FROM tasks WHERE organization_id=? AND id=?", "org", TASK))
                .thenReturn(Map.of("id", TASK, "currentVersionId", "effective", "originalCreatorId", "another"));
        when(db.one("SELECT * FROM task_versions WHERE organization_id=? AND id=?", "org", "effective"))
                .thenReturn(Map.of("id", "effective"));
        when(db.list(startsWith("SELECT user_id FROM task_version_assignees"), eq("org"), eq("effective"))).thenReturn(List.of());
        TaskService service = new TaskService(db, access, mock(Events.class), java.time.Clock.systemUTC(), mock(ExpiryService.class));
        assertThrows(ApiException.class, () -> service.detail(ACTOR, TASK));
        verify(db, never()).list(startsWith("SELECT id,display_name FROM users"), any(Object[].class));
    }
}
