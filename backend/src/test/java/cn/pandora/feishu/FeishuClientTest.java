package cn.pandora.feishu;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.*;
import java.net.*;
import java.net.http.HttpClient;
import java.nio.charset.StandardCharsets;
import java.time.*;
import java.util.*;
import java.util.concurrent.atomic.AtomicInteger;
import static org.junit.jupiter.api.Assertions.*;

class FeishuClientTest {
    HttpServer server;
    final ObjectMapper mapper=new ObjectMapper();
    final AtomicInteger tokens=new AtomicInteger();
    final List<Map<String,Object>> messages=new ArrayList<>();
    final Queue<String> responses=new ArrayDeque<>();
    int messageStatus=200;
    String tokenResponse="{\"code\":0,\"tenant_access_token\":\"fake-token\",\"expire\":7200}";
    FeishuClient client;
    @BeforeEach void start() throws Exception {
        server=HttpServer.create(new InetSocketAddress("127.0.0.1",0),0);
        server.createContext("/",e->{
            String response;
            int status=200;
            if(e.getRequestURI().getPath().contains("tenant_access_token")){
                tokens.incrementAndGet();response=tokenResponse;
            }else{
                assertEquals("Bearer fake-token",e.getRequestHeaders().getFirst("Authorization"));
                assertEquals("receive_id_type=open_id",e.getRequestURI().getQuery());
                messages.add(mapper.readValue(e.getRequestBody(),Map.class));
                response=responses.isEmpty()?"{\"code\":0,\"data\":{\"message_id\":\"om_fake\"}}":responses.remove();status=messageStatus;
            }
            byte[] bytes=response.getBytes(StandardCharsets.UTF_8);e.sendResponseHeaders(status,bytes.length);
            e.getResponseBody().write(bytes);e.close();
        });server.start();
        client=new FeishuClient(new FeishuSettings("cli_test","secret","org",true),mapper,HttpClient.newHttpClient(),
                URI.create("http://127.0.0.1:"+server.getAddress().getPort()),Clock.systemUTC());
    }
    @AfterEach void stop(){server.stop(0);}
    @Test void sendsStableUuidAndCachesToken() throws Exception {
        assertTrue(client.send("stable-id","ou_testuser","测试通知").success());
        assertTrue(client.send("stable-id","ou_testuser","测试通知").success());
        assertEquals(1,tokens.get());assertEquals("stable-id",messages.getFirst().get("uuid"));
        assertEquals("ou_testuser",messages.getFirst().get("receive_id"));
        assertEquals("测试通知",mapper.readTree((String)messages.getFirst().get("content")).path("text").asText());
    }
    @Test void expiredTokenRefreshesOnce(){responses.add("{\"code\":99991663}");assertTrue(client.send("id","ou_testuser","test").success());assertEquals(2,tokens.get());}
    @Test void permissionFailureDoesNotRetry(){responses.add("{\"code\":230006,\"msg\":\"private details\"}");var r=client.send("id","ou_testuser","test");assertFalse(r.success());assertFalse(r.retryable());assertFalse(r.detail().contains("private details"));}
    @Test void throttlingCanRetry(){messageStatus=429;responses.add("{\"code\":99991400}");assertTrue(client.send("id","ou_testuser","test").retryable());}
    @Test void missingMessageIdIsNotReportedSent(){responses.add("{\"code\":0,\"data\":{}}");var r=client.send("id","ou_testuser","test");assertFalse(r.success());assertFalse(r.retryable());}
    @Test void authFailureDoesNotLeakSecret(){tokenResponse="{\"code\":10003,\"msg\":\"secret\"}";var r=client.send("id","ou_testuser","test");assertFalse(r.success());assertFalse(r.detail().contains("secret"));assertTrue(messages.isEmpty());}
    @Test void settingsRequireMatchingOrganization(){var s=new FeishuSettings("cli_test","secret","org",true);assertTrue(s.enabled("org"));assertFalse(s.enabled("other"));assertFalse(new FeishuSettings("","secret","org",true).enabled("org"));}
}
