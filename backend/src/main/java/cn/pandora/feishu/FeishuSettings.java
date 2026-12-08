package cn.pandora.feishu;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

/** Server-only application credentials, scoped to exactly one Pandora organization. */
@Component
public class FeishuSettings {
    private final String appId,appSecret,organizationId;
    private final boolean enabled;
    public FeishuSettings(@Value("${pandora.feishu.app-id:}") String appId,
                          @Value("${pandora.feishu.app-secret:}") String appSecret,
                          @Value("${pandora.feishu.organization-id:}") String organizationId,
                          @Value("${pandora.feishu.enabled:false}") boolean enabled) {
        this.appId=appId.trim();this.appSecret=appSecret.trim();this.organizationId=organizationId.trim();this.enabled=enabled;
    }
    public String appId(){return appId;}
    public String appSecret(){return appSecret;}
    public boolean configured(String org){return organizationId.equals(org)&&!appId.isEmpty()&&!appSecret.isEmpty();}
    public boolean enabled(String org){return enabled&&configured(org);}
}
