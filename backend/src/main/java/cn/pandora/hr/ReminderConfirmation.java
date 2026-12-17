package cn.pandora.hr;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Clock;
import java.util.*;
import java.util.function.Supplier;
import java.util.function.ToIntFunction;

import static cn.pandora.common.Db.s;

@Service
public class ReminderConfirmation {
    private final Db db;
    private final Clock clock;
    private final TransactionTemplate tx;

    public ReminderConfirmation(Db db, Clock clock, PlatformTransactionManager manager) {
        this.db=db;this.clock=clock;this.tx=new TransactionTemplate(manager);
    }

    public Map<String,Object> preview(Actor actor, String channel, List<Map<String,Object>> candidates) {
        String id=Db.id();
        db.update("INSERT INTO hr_reminder_confirmations(id,organization_id,actor_id,channel,candidate_hash,expires_at) "
                +"VALUES(?,?,?,?,?,?)",id,actor.organizationId(),actor.id(),channel,hash(candidates),
                clock.millis()+300_000);
        var scope=candidates.stream().map(candidate->{
            Map<String,Object> row=new LinkedHashMap<>();
            for(String field:List.of("contractCode","displayName","recipientName","relationship","endDate"))
                row.put(field,candidate.get(field));
            row.put("ready","ready".equals(candidate.get("sms".equals(channel)?"reason":"feishuStatus")));
            return row;
        }).toList();
        long ready=scope.stream().filter(row->Boolean.TRUE.equals(row.get("ready"))).count();
        return Map.of("confirmationId",id,"channel",channel,"candidates",candidates.size(),"ready",ready,
                "expiresInSeconds",300,"scope",scope);
    }

    public Map<String,Object> confirm(Actor actor, String channel, String id,
                                       Supplier<List<Map<String,Object>>> candidates,
                                       ToIntFunction<List<Map<String,Object>>> enqueue) {
        if(id==null||id.isBlank())throw new ApiException(428,"PRECONDITION_REQUIRED","请先预览提醒名单");
        return Objects.requireNonNull(tx.execute(status->{
            var row=db.find("SELECT * FROM hr_reminder_confirmations WHERE id=? FOR UPDATE",id);
            if(row==null||!actor.organizationId().equals(s(row,"organizationId"))
                    ||!actor.id().equals(s(row,"actorId"))||!channel.equals(s(row,"channel")))
                throw new ApiException(409,"REMINDER_REVIEW_REQUIRED","请重新预览提醒名单");
            if(row.get("queued")!=null)return Map.of("queued",((Number)row.get("queued")).intValue(),"replayed",true);
            db.one("SELECT id FROM organizations WHERE id=? FOR UPDATE",actor.organizationId());
            long expiry=((Number)row.get("expiresAt")).longValue();
            if(expiry<=clock.millis())
                throw new ApiException(409,"REMINDER_REVIEW_REQUIRED","提醒名单已变化或确认已过期，请重新预览");
            var current=candidates.get();
            if(!s(row,"candidateHash").equals(hash(current)))
                throw new ApiException(409,"REMINDER_REVIEW_REQUIRED","提醒名单已变化或确认已过期，请重新预览");
            int queued=enqueue.applyAsInt(current);
            db.update("UPDATE hr_reminder_confirmations SET queued=? WHERE id=?",queued,id);
            return Map.of("queued",queued,"replayed",false);
        }));
    }

    private String hash(List<Map<String,Object>> candidates) {
        // Include recipient targets and eligibility; ordering from SQL must not affect the review.
        List<String> rows=new ArrayList<>();
        for(var c:candidates){
            List<Object> row=new ArrayList<>();
            for(String key:List.of("contractId","subjectEmployeeId","recipientId","band","endDate","phone","reason",
                    "openId","feishuStatus","contractCode","displayName","recipientName","relationship"))
                row.add(c.get(key));
            rows.add(db.json(row));
        }
        Collections.sort(rows);
        try {
            byte[] bytes=MessageDigest.getInstance("SHA-256").digest(String.join("\n",rows).getBytes(StandardCharsets.UTF_8));
            return HexFormat.of().formatHex(bytes);
        } catch(NoSuchAlgorithmException e){throw new IllegalStateException(e);}
    }
}
