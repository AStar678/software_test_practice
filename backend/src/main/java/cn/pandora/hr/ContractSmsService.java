package cn.pandora.hr;

import cn.pandora.auth.Actor;
import cn.pandora.auth.CompanyTree;
import cn.pandora.common.Db;
import cn.pandora.sms.SmsOutboxRepository;
import cn.pandora.sms.SmsSettings;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import java.sql.Date;
import java.time.*;
import java.time.temporal.ChronoUnit;
import java.util.*;
import static cn.pandora.common.Db.*;

@Service
public class ContractSmsService {
    private final Db db;
    private final CompanyTree tree;
    private final HrAccessService access;
    private final SmsSettings sms;
    private final SmsOutboxRepository outbox;
    private final Clock clock;
    private final TransactionTemplate tx;
    private final boolean enabled;
    private final Set<String> allowed;
    private final ReminderConfirmation confirmation;

    public ContractSmsService(Db db, CompanyTree tree, HrAccessService access, SmsSettings sms,
                              SmsOutboxRepository outbox, Clock clock, PlatformTransactionManager manager, ReminderConfirmation confirmation,
                              @Value("${pandora.hr.contract-sms-enabled:false}") boolean enabled,
                              @Value("${pandora.hr.sms-allowed-phones:}") String allowedPhones) {
        this.db=db; this.tree=tree; this.access=access; this.sms=sms; this.outbox=outbox; this.clock=clock;
        this.tx=new TransactionTemplate(manager); this.enabled=enabled; this.confirmation=confirmation;
        this.allowed=new HashSet<>();
        for(String phone:allowedPhones.split(",")) if(!phone.isBlank()) allowed.add(phone.trim());
    }

    public static int band(long days) {
        return ContractReminderCandidates.band(days);
    }

    public Map<String,Object> status(Actor actor) {
        access.require(actor);
        var result=new LinkedHashMap<String,Object>();
        result.put("enabled",enabled); result.put("gatewayEnabled",sms.gatewayEnabled());
        result.put("gatewayLastSeen",sms.gatewayLastSeen());
        result.put("restrictedRecipients",!allowed.isEmpty());
        result.put("preview",preview(actor.organizationId()));
        var recent=db.list("SELECT a.contract_id,c.employee_id AS subject_id,c.contract_code,u.display_name,"
                +"r.display_name AS recipient_name,o.recipient,o.status,o.result_detail,o.created_at,o.sent_at,a.band "
                +"FROM hr_contract_alerts a JOIN sms_outbox o ON o.organization_id=a.organization_id AND o.id=a.outbox_id "
                +"JOIN hr_contracts c ON c.organization_id=a.organization_id AND c.id=a.contract_id "
                +"JOIN users u ON u.organization_id=c.organization_id AND u.id=c.employee_id "
                +"JOIN users r ON r.organization_id=a.organization_id AND r.id=a.employee_id "
                +"WHERE a.organization_id=? ORDER BY o.created_at DESC LIMIT 30",actor.organizationId());
        for(var row:recent) row.put("recipient",SmsSettings.maskPhone(s(row,"recipient")));
        result.put("recent",recent); return result;
    }

    public Map<String,Object> manualPreview(Actor actor) {
        access.require(actor);
        var result=new LinkedHashMap<>(confirmation.preview(actor,"sms",candidates(actor.organizationId())));
        result.put("enabled",enabled&&sms.gatewayEnabled());
        return result;
    }

    public Map<String,Object> scan(Actor actor,String confirmationId) {
        access.require(actor);
        var result=new LinkedHashMap<>(confirmation.confirm(actor,"sms",confirmationId,
                ()->candidates(actor.organizationId()),items->enqueue(actor.organizationId(),items)));
        result.put("enabled",enabled&&sms.gatewayEnabled());
        return result;
    }

    public void scanAll() {
        if(!enabled || !sms.gatewayEnabled()) return;
        for(var org:db.list("SELECT id FROM organizations")) scanOrganization(s(org,"id"));
    }

    public int scanOrganization(String org) {
        if(!enabled || !sms.gatewayEnabled()) return 0;
        return Objects.requireNonNull(tx.execute(status -> {
            // Serializes scheduled/manual scans and quota accounting for this organization.
            db.one("SELECT id FROM organizations WHERE id=? FOR UPDATE",org);
            return enqueue(org,candidates(org));
        }));
    }

    private int enqueue(String org,List<Map<String,Object>> candidates) {
        if(!enabled || !sms.gatewayEnabled()) return 0;
        int remaining=Math.max(0,sms.dailyLimit()-outbox.countToday(org));
        int queued=0;
        for(var candidate:candidates) {
            if(queued>=remaining) break;
            if(!"ready".equals(candidate.get("reason"))) continue;
            String contract=s(candidate,"contractId"), recipientId=s(candidate,"recipientId");
            int band=((Number)candidate.get("band")).intValue();
            Date end=Date.valueOf(s(candidate,"endDate"));
            if(db.find("SELECT 1 AS ok FROM hr_contract_alerts WHERE organization_id=? AND contract_id=? "
                    +"AND employee_id=? AND band=? AND end_date=?",org,contract,recipientId,band,end)!=null) continue;
            String id=Db.id();
            String content="【潘多拉】"+s(candidate,"displayName")+"的劳动合同将于"+end
                    +"到期（剩余"+candidate.get("daysLeft")+"天），请及时联系人事办理续签。";
            outbox.enqueue(id,org,s(candidate,"phone"),content,"hr-contract:"+id,null);
            db.update("INSERT INTO hr_contract_alerts(organization_id,contract_id,employee_id,band,end_date,outbox_id) "
                    +"VALUES(?,?,?,?,?,?)",org,contract,recipientId,band,end,id);
            queued++;
        }
        return queued;
    }

    public void cancelObsoleteQueued() {
        for(var orgRow:db.list("SELECT DISTINCT o.organization_id AS id FROM sms_outbox o JOIN hr_contract_alerts a "
                +"ON a.organization_id=o.organization_id AND a.outbox_id=o.id WHERE o.status='PENDING'")) {
            String org=s(orgRow,"id");
            var eligible=candidates(org);
            for(var row:db.list("SELECT o.id,o.recipient,a.contract_id,a.employee_id,a.end_date FROM sms_outbox o "
                    +"JOIN hr_contract_alerts a ON a.organization_id=o.organization_id AND a.outbox_id=o.id "
                    +"WHERE o.organization_id=? AND o.status='PENDING'",org)) {
                boolean valid=eligible.stream().anyMatch(c -> "ready".equals(c.get("reason"))
                        && Objects.equals(s(c,"contractId"),s(row,"contractId"))
                        && Objects.equals(s(c,"recipientId"),s(row,"employeeId"))
                        && Objects.equals(s(c,"endDate"),s(row,"endDate"))
                        && Objects.equals(s(c,"phone"),s(row,"recipient")));
                if(!enabled || !valid) db.update("UPDATE sms_outbox SET status='FAILED',result_detail='合同或接收人已变更，取消发送' "
                        +"WHERE organization_id=? AND id=? AND status='PENDING'",org,s(row,"id"));
            }
        }
    }

    private List<Map<String,Object>> preview(String org) {
        var result=candidates(org);
        for(var row:result) row.put("phone",SmsSettings.maskPhone(s(row,"phone")));
        return result;
    }

    private List<Map<String,Object>> candidates(String org) {
        var items=new ContractReminderCandidates(db,tree,clock).candidates(org);
        for(var item:items) if("ready".equals(item.get("reason")) && !allowed.isEmpty() && !allowed.contains(s(item,"phone")))
            item.put("reason","restricted_phone");
        return items;
    }
}
