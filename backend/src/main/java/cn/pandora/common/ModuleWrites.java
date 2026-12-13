package cn.pandora.common;

import cn.pandora.auth.Actor;
import cn.pandora.auth.AuthService;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.ObjectNode;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;

import java.util.*;

import static cn.pandora.common.Db.n;
import static cn.pandora.common.Db.s;

/**
 * Idempotent writes for the two new independent domains. Unlike the original task writes, these
 * commands carry their own authorization version and re-check current authority before a cached
 * response may be replayed. A revoked scope therefore cannot resurrect an old response.
 */
@Component
public class ModuleWrites {
    public enum Module {
        CUSTOMER_BUSINESS("customer_business_version","customerBusinessVersion"),
        HR("hr_access_version","hrAccessVersion");

        private final String column;
        private final String camel;

        Module(String column,String camel) { this.column = column; this.camel = camel; }
    }

    private final Db db;
    private final TransactionTemplate tx;
    private final ObjectMapper mapper;
    private final AuthService auth;

    public ModuleWrites(Db db, TransactionTemplate tx, ObjectMapper mapper, AuthService auth) {
        this.db = db;
        this.tx = tx;
        this.mapper = mapper;
        this.auth = auth;
    }

    public record Outcome(Map<String,Object> replayable, Map<String,Object> oneTimeOnly) {
        public static Outcome of(Map<String,Object> replayable) { return new Outcome(replayable, Map.of()); }
    }

    public Map<String,Object> run(Actor actor, String key, String scope, Object body, String ifMatch,
                                  Module module, Runnable authorize, java.util.function.Supplier<Map<String,Object>> work) {
        return runOutcome(actor, key, scope, body, ifMatch, module, authorize,
                () -> Outcome.of(work.get()));
    }

    /**
     * Same module-version fencing as run(), but a one-time secret is returned only on the first
     * successful response and never stored in the idempotency cache.
     */
    public Map<String,Object> runOutcome(Actor actor, String key, String scope, Object body, String ifMatch,
                                         Module module, Runnable authorize,
                                         java.util.function.Supplier<Outcome> work) {
        if (key == null || !key.matches("[A-Za-z0-9._:-]{8,80}"))
            throw new ApiException(400, "IDEMPOTENCY_KEY_REQUIRED", "请提供有效的操作凭证后再提交");
        String digest = AuthService.hash(scope + "\n" + canonical(mapper.valueToTree(body)) + "\n" + Objects.toString(ifMatch, ""));
        return tx.execute(status -> {
            var organization = db.one("SELECT * FROM organizations WHERE id=? FOR UPDATE", actor.organizationId());
            var user = auth.account(actor);
            Actor current = auth.actor(user);
            if (!actor.withSessionPurpose("app").equals(current))
                throw new ApiException(409, "AUTHORIZATION_CHANGED", "权限已更新，请重新读取后操作");
            authorize.run();
            long moduleVersion = n(organization, module.camel);
            var previous = db.find("SELECT * FROM idempotency_keys WHERE organization_id=? AND user_id=? AND scope=? AND key_value=?",
                    actor.organizationId(), actor.id(), scope, key);
            if (previous != null) {
                if (!digest.equals(s(previous, "requestHash")))
                    throw new ApiException(409, "IDEMPOTENCY_CONFLICT", "同一幂等键不能用于不同请求");
                var cached = db.parse(s(previous, "responseJson"));
                Object savedVersion = cached.remove("_moduleVersion");
                Object savedAuthz = cached.remove("_authzVersion");
                if (!(savedVersion instanceof Number value) || value.longValue() != moduleVersion
                        || !(savedAuthz instanceof Number authz) || authz.longValue() != n(organization, "authzVersion"))
                    throw new ApiException(409, "AUTHORIZATION_CHANGED", "权限已变化，请使用新请求");
                return cached;
            }
            Outcome outcome = work.get();
            var after = db.one("SELECT authz_version," + module.column + " FROM organizations WHERE id=?", actor.organizationId());
            Map<String,Object> stored = new LinkedHashMap<>(outcome.replayable());
            stored.put("_moduleVersion", n(after, module.camel));
            stored.put("_authzVersion", n(after, "authzVersion"));
            db.update("INSERT INTO idempotency_keys(organization_id,user_id,scope,key_value,request_hash,response_json) VALUES(?,?,?,?,?,?)",
                    actor.organizationId(), actor.id(), scope, key, digest, db.json(stored));
            Map<String,Object> response = new LinkedHashMap<>(outcome.replayable());
            response.putAll(outcome.oneTimeOnly());
            return response;
        });
    }

    private JsonNode canonical(JsonNode node) {
        if (node.isObject()) {
            ObjectNode result = mapper.createObjectNode();
            List<String> names = new ArrayList<>();
            node.fieldNames().forEachRemaining(names::add);
            Collections.sort(names);
            names.forEach(name -> result.set(name, canonical(node.get(name))));
            return result;
        }
        if (node.isArray()) {
            ArrayNode result = mapper.createArrayNode();
            node.forEach(value -> result.add(canonical(value)));
            return result;
        }
        return node;
    }
}
