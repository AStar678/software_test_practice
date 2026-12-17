package cn.pandora.hr;

import cn.pandora.auth.CompanyTree;
import cn.pandora.common.Db;
import java.time.*;
import java.time.temporal.ChronoUnit;
import java.util.*;
import static cn.pandora.common.Db.*;

/** Shared eligibility and current reporting relationships for every contract reminder channel. */
public final class ContractReminderCandidates {
    private final Db db;
    private final CompanyTree tree;
    private final Clock clock;
    public ContractReminderCandidates(Db db,CompanyTree tree,Clock clock) {this.db=db;this.tree=tree;this.clock=clock;}
    public static int band(long days) {
        if(days<0 || days>30)return -1;
        return days<=1?1:days<=7?7:30;
    }
    public List<Map<String,Object>> candidates(String org) {
        var company=db.one("SELECT time_zone FROM organizations WHERE id=?",org);
        LocalDate today=LocalDate.now(clock.withZone(ZoneId.of(s(company,"timeZone"))));
        var snapshot=tree.of(org);
        List<Map<String,Object>> result=new ArrayList<>();
        if(!snapshot.valid()) return result;
        var contracts=ContractExpiry.eligible(db,org,today,today,today.plusDays(30));
        for(var contract:contracts) {
            var node=snapshot.nodes().get(s(contract,"employeeId"));
            if(node==null) continue;
            var recipients=new LinkedHashSet<String>(); recipients.add(s(contract,"employeeId"));
            String manager=s(node,"managerId"); if(manager!=null) recipients.add(manager);
            String endDate=s(contract,"effectiveEndDate");
            long days=ChronoUnit.DAYS.between(today,LocalDate.parse(endDate));
            for(String recipient:recipients) {
                var user=db.find("SELECT u.display_name,u.phone,u.login_phone FROM users u JOIN principals p "
                        +"ON p.organization_id=u.organization_id AND p.id=u.id AND p.active=1 AND p.account_type='employee' "
                        +"WHERE u.organization_id=? AND u.id=? AND u.active=1",org,recipient);
                if(user==null) continue;
                String phone=s(user,"phone");
                if(phone==null || phone.isBlank()) phone=s(user,"loginPhone");
                phone=phone==null?"":phone.replaceAll("[\\s()-]","");
                if(phone.startsWith("+86")) phone=phone.substring(3);
                var item=new LinkedHashMap<String,Object>();
                item.put("subjectEmployeeId",s(contract,"employeeId")); item.put("contractId",s(contract,"id")); item.put("displayName",s(contract,"displayName"));
                item.put("recipientId",recipient); item.put("recipientName",s(user,"displayName"));
                item.put("relationship",recipient.equals(s(contract,"employeeId"))?"员工本人":"直属上级");
                item.put("contractCode",s(contract,"contractCode"));
                item.put("phone",phone); item.put("endDate",endDate);
                item.put("daysLeft",days); item.put("band",band(days));
                item.put("reason",!phone.matches("1[3-9][0-9]{9}")?"invalid_phone":
                        "ready");
                result.add(item);
            }
        }
        return result;
    }
}
