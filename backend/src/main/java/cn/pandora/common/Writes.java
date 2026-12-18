package cn.pandora.common;

import cn.pandora.admin.OrganizationConstraints;
import cn.pandora.auth.*;
import com.fasterxml.jackson.databind.*;
import com.fasterxml.jackson.databind.node.*;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;
import java.util.*;
import java.util.function.Supplier;
import java.util.function.Predicate;
import static cn.pandora.common.Db.*;

@Component
public class Writes {
    private final Db db; private final TransactionTemplate tx; private final ObjectMapper mapper; private final AuthService auth;
    private final OrganizationConstraints constraints;
    public Writes(Db db,TransactionTemplate tx,ObjectMapper mapper,AuthService auth,OrganizationConstraints constraints) {
        this.db=db;this.tx=tx;this.mapper=mapper;this.auth=auth;this.constraints=constraints;
    }

    /**
     * A command outcome split into the part that may be replayed from the idempotency cache and the
     * part that may be shown exactly once. One-time credentials (initial passwords) go in the second
     * part, so a lost response can never re-display a secret and the cache never stores one.
     */
    public record Outcome(Map<String,Object> replayable, Map<String,Object> oneTimeOnly) {
        public static Outcome of(Map<String,Object> replayable) { return new Outcome(replayable, Map.of()); }
    }

    public Map<String,Object> run(Actor actor,String key,String scope,Object body,String ifMatch,Supplier<Map<String,Object>> work) {
        return runOutcome(actor,key,scope,body,ifMatch,() -> Outcome.of(work.get()));
    }

    public Map<String,Object> run(Actor actor, String key, String scope, Object body, String ifMatch,
                                  Predicate<Map<String,Object>> checkCustomerLinkReplay,
                                  Supplier<Map<String,Object>> work) {
        return runOutcome(actor, key, scope, body, ifMatch, checkCustomerLinkReplay, () -> Outcome.of(work.get()));
    }

    /**
     * Only private daily items and creation of a fresh, server-generated task identity are
     * independent of other actors' writes. The shared company fence blocks authority changes;
     * a separate actor mutex preserves idempotency without locking assignee user FK rows.
     * Existing task edits, reparenting and organization commands must use run()/runOutcome().
     */
    public Map<String,Object> runIndependent(Actor actor,String key,String scope,Object body,String ifMatch,
                                             Supplier<Map<String,Object>> work) {
        return runIndependent(actor,key,scope,body,ifMatch,null,work);
    }

    public Map<String,Object> runIndependent(Actor actor,String key,String scope,Object body,String ifMatch,
                                             Predicate<Map<String,Object>> checkCustomerLinkReplay,
                                             Supplier<Map<String,Object>> work) {
        if (!("POST:/tasks".equals(scope) || "POST /daily-items".equals(scope)
                || scope.matches("(?:PATCH|DELETE) /daily-items/[^/]+")))
            throw new IllegalArgumentException("This command requires the exclusive company write boundary");
        return runOutcome(actor,key,scope,body,ifMatch,checkCustomerLinkReplay,()->Outcome.of(work.get()),true);
    }

    /**
     * Return a previously committed response for the same idempotency key without running the
     * command. Used by commands that must fetch an external resource before entering their short
     * write transaction: a retry of a successful request must replay the result without another
     * network call. Returns {@code null} when this key has not committed yet.
     */
    public Map<String,Object> replayIfPresent(Actor actor,String key,String scope,Object body,String ifMatch) {
        if(key==null || !key.matches("[A-Za-z0-9._:-]{8,80}")) throw new ApiException(400,"IDEMPOTENCY_KEY_REQUIRED","请提供有效的操作凭证后再提交");
        String digest=AuthService.hash(scope+"\n"+canonical(mapper.valueToTree(body))+"\n"+Objects.toString(ifMatch,""));
        var previous=db.find("SELECT * FROM idempotency_keys WHERE organization_id=? AND user_id=? AND scope=? AND key_value=?",actor.organizationId(),actor.id(),scope,key);
        if(previous==null) return null;
        if(!digest.equals(s(previous,"requestHash"))) throw new ApiException(409,"IDEMPOTENCY_CONFLICT","同一幂等键不能用于不同请求");
        var cached=db.parse(s(previous,"responseJson"));
        Object saved=cached.remove("_authzVersion");
        cached.remove("_linkVersion");
        var org=db.one("SELECT authz_version FROM organizations WHERE id=?",actor.organizationId());
        if(!(saved instanceof Number value) || value.longValue()!=n(org,"authzVersion"))
            throw new ApiException(409,"AUTHORIZATION_CHANGED","权限已变化，请使用新请求");
        return cached;
    }

    /**
     * Same transaction and idempotency contract, for commands that return a one-time secret. Named
     * separately because Java cannot overload on a generic type argument.
     */
    public Map<String,Object> runOutcome(Actor actor,String key,String scope,Object body,String ifMatch,Supplier<Outcome> work) {
        return runOutcome(actor, key, scope, body, ifMatch, null, work);
    }

    private Map<String,Object> runOutcome(Actor actor, String key, String scope, Object body, String ifMatch,
                                         Predicate<Map<String,Object>> checkCustomerLinkReplay,
                                         Supplier<Outcome> work) {
        return runOutcome(actor,key,scope,body,ifMatch,checkCustomerLinkReplay,work,false);
    }

    private Map<String,Object> runOutcome(Actor actor, String key, String scope, Object body, String ifMatch,
                                         Predicate<Map<String,Object>> checkCustomerLinkReplay,
                                         Supplier<Outcome> work, boolean independent) {
        if(key==null || !key.matches("[A-Za-z0-9._:-]{8,80}")) throw new ApiException(400,"IDEMPOTENCY_KEY_REQUIRED","请提供有效的操作凭证后再提交");
        String digest=AuthService.hash(scope+"\n"+canonical(mapper.valueToTree(body))+"\n"+Objects.toString(ifMatch,""));
        return tx.execute(status->{
            // Cross-object mutations retain the exclusive lock (including parent-cycle protection).
            var org=db.one("SELECT * FROM organizations WHERE id=?"+(independent?" FOR SHARE":" FOR UPDATE"),actor.organizationId());
            if (independent) {
                // Acquire X directly even when the guard exists; INSERT IGNORE followed by
                // a lock upgrade can deadlock two retries of the same actor.
                db.update("INSERT INTO actor_write_guards(organization_id,actor_id) VALUES(?,?) "
                        + "ON DUPLICATE KEY UPDATE actor_id=actor_id",actor.organizationId(),actor.id());
            }
            var user=auth.account(actor);
            if(!actor.withSessionPurpose("app").equals(auth.actor(user))) throw new ApiException(409,"AUTHORIZATION_CHANGED","权限已更新，请重新读取后操作");
            // A reviewed V4 mapping must be complete before formal business writes start. Administration
            // repair scopes stay available so the mapping can be finished through the console, and old
            // idempotency replays cannot bypass the gate because it runs before the cache lookup
            // (Migration Plan §2, DEV-001/002).
            if(!scope.contains("/admin/") && !constraints.formalWritesReady(actor.organizationId()))
                throw new ApiException(409,"ORGANIZATION_MAPPING_INCOMPLETE",
                        "组织部门/职位映射尚未完成，正式业务写入暂不可用，请管理员在管理端补齐映射");
            var previous=db.find("SELECT * FROM idempotency_keys WHERE organization_id=? AND user_id=? AND scope=? AND key_value=?",actor.organizationId(),actor.id(),scope,key);
            if(previous!=null) {
                if(!digest.equals(s(previous,"requestHash"))) throw new ApiException(409,"IDEMPOTENCY_CONFLICT","同一幂等键不能用于不同请求");
                var cached=db.parse(s(previous,"responseJson"));
                Object saved=cached.remove("_authzVersion");
                Object savedLink=cached.remove("_linkVersion");
                if(!(saved instanceof Number value) || value.longValue()!=n(org,"authzVersion"))
                    throw new ApiException(409,"AUTHORIZATION_CHANGED","权限已变化，请使用新请求");
                if (checkCustomerLinkReplay != null && checkCustomerLinkReplay.test(cached)
                        && (!(savedLink instanceof Number link) || link.longValue() != n(org, "customerLinkVersion")))
                    throw new ApiException(409,"AUTHORIZATION_CHANGED","权限已变化，请使用新请求");
                return cached;
            }
            Outcome outcome=work.get();
            // Store the version as it stands *after* the command: an idempotent retry of the same
            // request must still replay, while any later authority change must invalidate the cache.
            var afterOrg=db.one("SELECT authz_version,customer_link_version FROM organizations WHERE id=?",actor.organizationId());
            Map<String,Object> stored=new LinkedHashMap<>(outcome.replayable());stored.put("_authzVersion",n(afterOrg,"authzVersion"));
            if (checkCustomerLinkReplay != null) stored.put("_linkVersion",n(afterOrg,"customerLinkVersion"));
            db.update("INSERT INTO idempotency_keys(organization_id,user_id,scope,key_value,request_hash,response_json) VALUES(?,?,?,?,?,?)",actor.organizationId(),actor.id(),scope,key,digest,db.json(stored));
            Map<String,Object> response=new LinkedHashMap<>(outcome.replayable());
            response.putAll(outcome.oneTimeOnly());
            return response;
        });
    }
    private JsonNode canonical(JsonNode node) {
        if(node.isObject()) { ObjectNode result=mapper.createObjectNode();List<String> names=new ArrayList<>();node.fieldNames().forEachRemaining(names::add);Collections.sort(names);names.forEach(k->result.set(k,canonical(node.get(k))));return result; }
        if(node.isArray()) {ArrayNode result=mapper.createArrayNode();node.forEach(v->result.add(canonical(v)));return result;}
        return node;
    }
    public static void checkVersion(String ifMatch,long version) {
        if(ifMatch==null || ifMatch.isBlank()) throw new ApiException(428,"PRECONDITION_REQUIRED","请先读取最新内容后再提交");
        if(!ifMatch.equals("\""+version+"\"")) throw new ApiException(412,"VERSION_CONFLICT","内容已更新，请刷新后重试");
    }
}
