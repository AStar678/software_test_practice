package cn.pandora.hr;

import cn.pandora.common.Db;

import java.sql.Date;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;

/** The effective-term and renewal rules shared by the expiry list and reminder channels. */
final class ContractExpiry {
    private ContractExpiry() {}

    static List<Map<String,Object>> eligible(Db db, String organizationId, LocalDate today,
                                             LocalDate earliestEnd, LocalDate latestEnd) {
        return db.list("""
                SELECT c.id,c.employee_id,c.contract_code,c.start_date,c.end_date,c.renewal_of_contract_id,
                       c.row_version,u.display_name,d.name AS department_name,t.name AS team_name,
                       term.effective_date,term.end_date AS effective_end_date,term.open_ended,term.termination_date
                FROM hr_contracts c JOIN users u ON u.organization_id=c.organization_id AND u.id=c.employee_id
                JOIN hr_contract_terms term ON term.organization_id=c.organization_id AND term.contract_id=c.id
                  AND term.effective_date=(SELECT MAX(t2.effective_date) FROM hr_contract_terms t2
                      WHERE t2.organization_id=c.organization_id AND t2.contract_id=c.id AND t2.effective_date<=?)
                LEFT JOIN employee_placements ep ON ep.organization_id=u.organization_id AND ep.employee_id=u.id
                LEFT JOIN departments d ON d.organization_id=ep.organization_id AND d.id=ep.department_id
                LEFT JOIN teams t ON t.organization_id=ep.organization_id AND t.id=ep.team_id
                WHERE c.organization_id=? AND u.active=1 AND c.start_date<=? AND term.termination_date IS NULL
                  AND NOT EXISTS (SELECT 1 FROM hr_contract_terms stopped WHERE stopped.organization_id=c.organization_id
                    AND stopped.contract_id=c.id AND stopped.termination_date<=?)
                  AND term.open_ended=0 AND term.end_date BETWEEN COALESCE(?,term.end_date) AND ?
                  AND NOT EXISTS (
                    SELECT 1 FROM hr_contracts r
                    JOIN hr_contract_terms renewal_term ON renewal_term.organization_id=r.organization_id
                      AND renewal_term.contract_id=r.id
                      AND renewal_term.effective_date=(
                        SELECT MAX(rt.effective_date) FROM hr_contract_terms rt
                        WHERE rt.organization_id=r.organization_id AND rt.contract_id=r.id
                          AND rt.effective_date<=DATE_ADD(term.end_date,INTERVAL 1 DAY))
                    WHERE r.organization_id=c.organization_id
                      AND r.employee_id=c.employee_id AND r.renewal_of_contract_id=c.id
                      AND NOT EXISTS (SELECT 1 FROM hr_contracts sibling WHERE sibling.organization_id=c.organization_id
                        AND sibling.employee_id=c.employee_id AND sibling.renewal_of_contract_id=c.id AND sibling.id<>r.id)
                      AND r.start_date=DATE_ADD(term.end_date,INTERVAL 1 DAY)
                      AND NOT EXISTS (SELECT 1 FROM hr_contract_terms stopped WHERE stopped.organization_id=r.organization_id
                        AND stopped.contract_id=r.id AND stopped.termination_date<=DATE_ADD(term.end_date,INTERVAL 1 DAY))
                      AND (renewal_term.termination_date IS NULL
                        OR renewal_term.termination_date>DATE_ADD(term.end_date,INTERVAL 1 DAY))
                      AND (renewal_term.open_ended=1
                        OR renewal_term.end_date>=DATE_ADD(term.end_date,INTERVAL 1 DAY)))
                ORDER BY term.end_date,c.id
                """, Date.valueOf(today), organizationId, Date.valueOf(today), Date.valueOf(today),
                earliestEnd == null ? null : Date.valueOf(earliestEnd), Date.valueOf(latestEnd));
    }
}
