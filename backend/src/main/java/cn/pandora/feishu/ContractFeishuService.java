package cn.pandora.feishu;

import cn.pandora.auth.*;
import cn.pandora.common.*;
import cn.pandora.hr.*;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import java.time.Clock;
import java.util.*;
import static cn.pandora.common.Db.*;

@Service
public class ContractFeishuService {
    private final Db db;
    private final HrAccessService access;
    private final FeishuSettings settings;
    private final FeishuClient client;
    private final ContractReminderCandidates candidates;
    private final TransactionTemplate tx;
    private final ReminderConfirmation confirmation;
    public ContractFeishuService(Db db,HrAccessService access,CompanyTree tree,Clock clock,
                                  FeishuSettings settings,FeishuClient client,PlatformTransactionManager manager,ReminderConfirmation confirmation) {
        this.db=db;this.access=access;this.settings=settings;this.client=client;
        this.candidates=new ContractReminderCandidates(db,tree,clock);this.tx=new TransactionTemplate(manager);this.confirmation=confirmation;
    }
    public Map<String,Object> status(Actor actor) {
        access.require(actor);
        var result=new LinkedHashMap<String,Object>();
        result.put("configured",settings.configured(actor.organizationId()));
        result.put("enabled",settings.enabled(actor.organizationId()));
        result.put("appId",settings.configured(actor.organizationId())?settings.appId():"");
        result.put("bindings",db.list("SELECT b.employee_id,b.open_id,u.display_name FROM employee_feishu_bindings b "
                +"JOIN users u ON u.organization_id=b.organization_id AND u.id=b.employee_id WHERE b.organization_id=? ORDER BY u.display_name",actor.organizationId()));
        result.put("preview",preview(actor.organizationId()));
        result.put("recent",db.list("SELECT o.id,o.contract_id,o.status,o.band,o.end_date,o.attempts,o.result_detail,"
                +"o.message_id,o.created_at,o.sent_at,u.display_name,r.display_name AS recipient_name "
                +"FROM feishu_contract_outbox o JOIN users u ON u.organization_id=o.organization_id AND u.id=o.subject_employee_id "
                +"JOIN users r ON r.organization_id=o.organization_id AND r.id=o.recipient_employee_id "
                +"WHERE o.organization_id=? ORDER BY o.created_at DESC LIMIT 30",actor.organizationId()));
        return result;
    }
    public Map<String,Object> bind(Actor actor,String employeeId,String openId) {
        access.require(actor);
        if(openId==null||!openId.matches("ou_[A-Za-z0-9_-]{8,125}"))throw new ApiException(400,"INVALID_INPUT","请输入有效的飞书 open_id（ou_ 开头）");
        return tx.execute(status->{
            db.one("SELECT id FROM organizations WHERE id=? FOR UPDATE",actor.organizationId());
            var employee=db.find("SELECT u.id FROM users u JOIN principals p ON p.organization_id=u.organization_id AND p.id=u.id "
                    +"AND p.account_type='employee' AND p.active=1 WHERE u.organization_id=? AND u.id=? AND u.active=1",actor.organizationId(),employeeId);
            if(employee==null)throw ApiException.notFound();
            var other=db.find("SELECT employee_id FROM employee_feishu_bindings WHERE organization_id=? AND open_id=? AND employee_id<>?",actor.organizationId(),openId,employeeId);
            if(other!=null)throw new ApiException(409,"FEISHU_ALREADY_BOUND","该飞书账号已绑定其他员工");
            db.update("INSERT INTO employee_feishu_bindings(organization_id,employee_id,open_id) VALUES(?,?,?) "
                    +"ON DUPLICATE KEY UPDATE open_id=VALUES(open_id),updated_at=UTC_TIMESTAMP(6)",actor.organizationId(),employeeId,openId);
            return Map.of("employeeId",employeeId,"bound",true);
        });
    }
    public Map<String,Object> unbind(Actor actor,String employeeId) {
        access.require(actor);
        return tx.execute(status->{
            db.one("SELECT id FROM organizations WHERE id=? FOR UPDATE",actor.organizationId());
            db.update("DELETE FROM employee_feishu_bindings WHERE organization_id=? AND employee_id=?",actor.organizationId(),employeeId);
            return Map.of("employeeId",employeeId,"bound",false);
        });
    }
    public Map<String,Object> manualPreview(Actor actor) {
        access.require(actor);
        var result=new LinkedHashMap<>(confirmation.preview(actor,"feishu",preview(actor.organizationId())));
        result.put("enabled",settings.enabled(actor.organizationId()));
        return result;
    }
    public Map<String,Object> scan(Actor actor,String confirmationId) {
        access.require(actor);
        var result=new LinkedHashMap<>(confirmation.confirm(actor,"feishu",confirmationId,
                ()->preview(actor.organizationId()),items->enqueue(actor.organizationId(),items)));
        result.put("enabled",settings.enabled(actor.organizationId()));
        return result;
    }
    public void scanAll() {
        for(var org:db.list("SELECT id FROM organizations"))if(settings.enabled(s(org,"id")))scanOrganization(s(org,"id"));
    }
    public int scanOrganization(String org) {
        if(!settings.enabled(org))return 0;
        return Objects.requireNonNull(tx.execute(status->{
            db.one("SELECT id FROM organizations WHERE id=? FOR UPDATE",org);
            return enqueue(org,preview(org));
        }));
    }
    private int enqueue(String org,List<Map<String,Object>> items) {
        if(!settings.enabled(org))return 0;
        int count=0;
        for(var c:items) {
            if(!"ready".equals(c.get("feishuStatus")))continue;
            var existing=db.find("SELECT id,status FROM feishu_contract_outbox WHERE organization_id=? AND contract_id=? "
                    +"AND recipient_employee_id=? AND end_date=? AND band=?",org,s(c,"contractId"),s(c,"recipientId"),s(c,"endDate"),c.get("band"));
            if(existing!=null)continue;
            String content="【潘多拉·劳动合同到期提醒】\n员工："+s(c,"displayName")+"\n合同到期日："+s(c,"endDate")
                    +"\n剩余："+c.get("daysLeft")+"天\n接收身份："+s(c,"relationship")+"\n请及时联系人事办理续签。";
            db.update("INSERT INTO feishu_contract_outbox(id,organization_id,contract_id,subject_employee_id,recipient_employee_id,"
                    +"recipient_open_id,end_date,band,content) VALUES(?,?,?,?,?,?,?,?,?)",Db.id(),org,s(c,"contractId"),s(c,"subjectEmployeeId"),
                    s(c,"recipientId"),s(c,"openId"),s(c,"endDate"),c.get("band"),content);
            count++;
        }
        return count;
    }
    public List<Map<String,Object>> preview(String org) {
        var result=candidates.candidates(org);
        for(var c:result) {
            c.remove("phone");c.remove("reason");
            var binding=db.find("SELECT open_id FROM employee_feishu_bindings WHERE organization_id=? AND employee_id=?",org,s(c,"recipientId"));
            c.put("openId",binding==null?null:s(binding,"openId"));
            c.put("feishuStatus",binding==null?"unbound":"ready");
        }
        return result;
    }
    public void dispatch() {
        // Retries stay within Feishu's message UUID deduplication period; never requeue indefinitely.
        db.update("UPDATE feishu_contract_outbox SET status='FAILED',result_detail='结果确认窗口已过，请人工核查，避免重复发送' "
                +"WHERE status IN ('PENDING','SENDING') AND first_attempt_at<DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 50 MINUTE)");
        db.update("UPDATE feishu_contract_outbox SET status=IF(attempts>=5,'FAILED','PENDING'),"
                +"result_detail='上次发送中断，等待结果重试',claimed_at=NULL WHERE status='SENDING' "
                +"AND claimed_at<DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 5 MINUTE)");
        for(var row:db.list("SELECT * FROM feishu_contract_outbox WHERE status='PENDING' "
                +"AND next_attempt_at<=UTC_TIMESTAMP(6) ORDER BY created_at LIMIT 10")) {
            String id=s(row,"id"),org=s(row,"organizationId");
            if(!settings.enabled(org))continue;
            if(db.update("UPDATE feishu_contract_outbox SET status='SENDING',claimed_at=UTC_TIMESTAMP(6),first_attempt_at=COALESCE(first_attempt_at,UTC_TIMESTAMP(6)),attempts=attempts+1 "
                    +"WHERE id=? AND status='PENDING'",id)!=1)continue;
            boolean valid=preview(org).stream().anyMatch(c->Objects.equals(s(c,"contractId"),s(row,"contractId"))
                    &&Objects.equals(s(c,"recipientId"),s(row,"recipientEmployeeId"))
                    &&Objects.equals(s(c,"endDate"),s(row,"endDate"))&&Objects.equals(s(c,"openId"),s(row,"recipientOpenId")));
            if(!valid){db.update("UPDATE feishu_contract_outbox SET status='CANCELLED',result_detail='合同、接收人或飞书绑定已变更' WHERE id=? AND status='SENDING'",id);continue;}
            var result=client.send(id,s(row,"recipientOpenId"),s(row,"content"));
            if(result.success())db.update("UPDATE feishu_contract_outbox SET status='SENT',message_id=?,result_detail=?,sent_at=UTC_TIMESTAMP(6) WHERE id=? AND status='SENDING'",result.messageId(),result.detail(),id);
            else db.update("UPDATE feishu_contract_outbox SET status=IF(? AND attempts<5,'PENDING','FAILED'),"
                    +"result_detail=?,claimed_at=NULL,next_attempt_at=DATE_ADD(UTC_TIMESTAMP(6),INTERVAL 60 SECOND) WHERE id=? AND status='SENDING'",result.retryable(),result.detail(),id);
        }
    }
}
