package cn.pandora.workspace;

import cn.pandora.common.Db;
import cn.pandora.common.Events;
import org.junit.jupiter.api.Test;

import java.time.Instant;
import java.util.*;
import java.util.stream.IntStream;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

class ReminderScanTest {
    @Test void futureTasksDoNotTriggerRecipientOrLedgerQueries() {
        Db db=mock(Db.class);Events events=mock(Events.class);
        Instant now=Instant.parse("2026-12-17T00:00:00Z");
        List<Map<String,Object>> tasks=IntStream.range(0,1200).mapToObj(i->Map.<String,Object>of(
                "id","task-"+i,"startAt",now.plusSeconds(86400).toString(),"dueAt",now.plusSeconds(172800).toString())).toList();
        when(db.list(startsWith("SELECT t.*"),eq("org"))).thenReturn(tasks);
        assertEquals(0,new ReminderService(db,events).createReminders("org",now));
        verify(db,times(1)).list(anyString(),eq("org"));
        verifyNoMoreInteractions(db);verifyNoInteractions(events);
    }

    @Test void reachedNodeStillResolvesActiveRecipientsAndRecordsOneNotification() {
        Db db=mock(Db.class);Events events=mock(Events.class);
        Instant start=Instant.parse("2026-12-17T00:00:00Z"),due=start.plusSeconds(100);
        Map<String,Object> task=Map.of("id","task","startAt",start.toString(),"dueAt",due.toString(),
                "currentVersionId","version","originalCreatorId","employee","title","Title");
        when(db.list(startsWith("SELECT t.*"),eq("org"))).thenReturn(List.of(task));
        when(db.find(startsWith("SELECT employee_id FROM task_business_owners"),eq("org"),eq("task"))).thenReturn(Map.of("employeeId","employee"));
        when(db.list(startsWith("SELECT user_id FROM task_version_assignees"),eq("org"),eq("version"))).thenReturn(List.of(Map.of("userId","employee")));
        when(db.find(startsWith("SELECT u.id FROM users"),eq("org"),eq("employee"))).thenReturn(Map.of("id","employee"));
        when(db.update(startsWith("INSERT IGNORE INTO reminder_receipts"),any(Object[].class))).thenReturn(1);
        when(events.scheduled(anyString(),anyString(),anyString(),anyString(),anyMap(),anyString(),anyString())).thenReturn("event");
        assertEquals(1,new ReminderService(db,events).createReminders("org",start.plusSeconds(80)));
        verify(events).scheduled(eq("org"),eq("task"),eq("task.reminder_20"),eq("employee"),anyMap(),eq("Title"),anyString());
    }
}
