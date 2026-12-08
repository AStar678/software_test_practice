package cn.pandora.feishu;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.JsonNode;
import org.springframework.stereotype.Component;
import java.net.URI;
import java.net.http.*;
import java.time.*;
import java.util.Map;

@Component
public class FeishuClient {
    public record Result(boolean success,boolean retryable,String messageId,String detail) {}
    private static final URI API=URI.create("https://open.feishu.cn");
    private final FeishuSettings settings;
    private final ObjectMapper mapper;
    private final HttpClient http;
    private final URI base;
    private final Clock clock;
    private String token;
    private Instant tokenExpires=Instant.EPOCH;
    @org.springframework.beans.factory.annotation.Autowired
    public FeishuClient(FeishuSettings settings,ObjectMapper mapper) {
        this(settings,mapper,HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build(),API,Clock.systemUTC());
    }
    FeishuClient(FeishuSettings settings,ObjectMapper mapper,HttpClient http,URI base,Clock clock) {
        this.settings=settings;this.mapper=mapper;this.http=http;this.base=base;this.clock=clock;
    }
    public Result send(String id,String openId,String content) {
        try {
            for(int attempt=0;attempt<2;attempt++) {
                String auth=accessToken();
                var response=post("/open-apis/im/v1/messages?receive_id_type=open_id",Map.of(
                        "receive_id",openId,"msg_type","text","content",mapper.writeValueAsString(Map.of("text",content)),"uuid",id),auth);
                int code=response.body.path("code").asInt(-1);
                if(code==99991663||code==99991668||code==99991671) {invalidate(auth);if(attempt==0)continue;}
                if(response.status>=200&&response.status<300&&code==0) {
                    String messageId=response.body.path("data").path("message_id").asText("");
                    if(messageId.isEmpty())return new Result(false,false,"","飞书响应缺少消息编号，请人工核查");
                    return new Result(true,false,messageId,"飞书已接受消息");
                }
                boolean retry=response.status==429||response.status>=500||code==99991400;
                return new Result(false,retry,"","飞书发送失败，错误码 "+code+"（HTTP "+response.status+"）");
            }
            return new Result(false,false,"","飞书访问凭证无效，请检查应用配置");
        }catch(InterruptedException e){Thread.currentThread().interrupt();return new Result(false,true,"","发送已中断，将重试");}
        catch(Exception e){return new Result(false,true,"","连接飞书失败，将重试");}
    }
    private synchronized String accessToken() throws Exception {
        if(token!=null&&clock.instant().isBefore(tokenExpires))return token;
        var r=post("/open-apis/auth/v3/tenant_access_token/internal",Map.of("app_id",settings.appId(),"app_secret",settings.appSecret()),null);
        String value=r.body.path("tenant_access_token").asText("");
        if(r.status!=200||r.body.path("code").asInt(-1)!=0||value.isEmpty())throw new IllegalStateException("Feishu authentication failed");
        int seconds=r.body.path("expire").asInt(0);
        if(seconds<=0)throw new IllegalStateException("Invalid token expiry");
        token=value;tokenExpires=clock.instant().plusSeconds(Math.max(1,seconds-60));return token;
    }
    private synchronized void invalidate(String previous){if(previous.equals(token)){token=null;tokenExpires=Instant.EPOCH;}}
    private record Response(int status,JsonNode body){}
    private Response post(String path,Map<String,Object> body,String token) throws Exception {
        var builder=HttpRequest.newBuilder(base.resolve(path)).timeout(Duration.ofSeconds(15))
                .header("Content-Type","application/json; charset=utf-8")
                .POST(HttpRequest.BodyPublishers.ofString(mapper.writeValueAsString(body)));
        if(token!=null)builder.header("Authorization","Bearer "+token);
        var r=http.send(builder.build(),HttpResponse.BodyHandlers.ofString());
        return new Response(r.statusCode(),mapper.readTree(r.body()));
    }
}
