package cn.pandora.mobile;

import static org.junit.Assert.*;

import org.junit.Test;

/** Wire-format checks for the push stream frames the server sends. */
public class PushEventTest {
  @Test
  public void parsesADeliveredNotification() {
    PushEvent event = PushEvent.parse(
        "{\"type\":\"notification\",\"id\":\"n1\",\"title\":\"分镜 v3 修改待审核\","
            + "\"summary\":\"亚里士多德提交了修改\",\"purpose\":\"修改资料待审\",\"category\":\"review\","
            + "\"taskId\":\"t9\",\"revoked\":false,\"sync\":false,\"at\":1796658577588}");
    assertEquals("notification", event.type);
    assertEquals("n1", event.id);
    assertEquals("需我审核", event.label());
    assertEquals("分镜 v3 修改待审核", event.displayTitle());
    assertEquals("需我审核：亚里士多德提交了修改", event.displayBody());
    assertFalse(event.urgent());
    assertFalse(event.sync);
  }

  @Test
  public void fallsBackToPurposeWhenTheCopyHasNoTitle() {
    PushEvent event = PushEvent.parse(
        "{\"id\":\"n2\",\"title\":null,\"summary\":\"\",\"purpose\":\"完成结果\","
            + "\"category\":\"result\",\"at\":1}");
    assertEquals("完成结果", event.displayTitle());
    assertTrue(event.displayBody().contains("请打开潘多拉查看详情"));
  }

  @Test
  public void onlyReminderCategoryWakesTheScreen() {
    PushEvent reminder = PushEvent.parse(
        "{\"id\":\"n3\",\"summary\":\"即将到期\",\"category\":\"reminder\",\"at\":1}");
    assertTrue(reminder.urgent());
    PushEvent review = PushEvent.parse(
        "{\"id\":\"n4\",\"summary\":\"待审核\",\"category\":\"review\",\"at\":1}");
    assertFalse(review.urgent());
  }

  @Test
  public void parsesAWithdrawalFrame() {
    PushEvent event = PushEvent.parse(
        "{\"type\":\"revoked\",\"eventId\":\"e1\",\"ids\":[\"n1\",\"n2\"],\"at\":2}");
    assertEquals("revoked", event.type);
    assertEquals(2, event.revokedIds.size());
    assertTrue(event.revokedIds.contains("n2"));
    assertTrue(event.revoked);
  }

  @Test
  public void ignoresGarbageFrames() {
    assertNull(PushEvent.parse(null));
    assertNull(PushEvent.parse(""));
    assertNull(PushEvent.parse("not-json"));
  }
}
