package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.ModuleWrites;
import org.springframework.web.bind.annotation.*;

import java.util.Map;

/** Store-only customer workspace: grants, profile, contacts, tasks and follow-up logs. */
@RestController
@RequestMapping("/api/v1/crm")
public class CrmController {
    private final CrmService crm;
    private final CrmPermissions permissions;
    private final CrmTaskQueryService taskQuery;
    private final CrmFollowUpService followUps;
    private final ModuleWrites writes;

    public CrmController(CrmService crm, CrmPermissions permissions, CrmTaskQueryService taskQuery,
                         CrmFollowUpService followUps,
                         ModuleWrites writes) {
        this.crm = crm;
        this.permissions = permissions;
        this.taskQuery = taskQuery;
        this.followUps = followUps;
        this.writes = writes;
    }

    @GetMapping("/summary")
    public Map<String,Object> summary(@RequestAttribute("actor") Actor actor) {
        return crm.summary(actor);
    }

    @GetMapping("/grants")
    public Map<String,Object> grants(@RequestAttribute("actor") Actor actor,
                                     @RequestParam Map<String,String> filters) {
        return crm.grants(actor, filters);
    }

    @PutMapping("/grants")
    public Map<String,Object> grant(@RequestAttribute("actor") Actor actor,
                                    @RequestHeader(value="Idempotency-Key", required=false) String key,
                                    @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PUT /crm/grants", input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> permissions.requireFounder(actor),
                () -> input.containsKey("grants") ? permissions.putGrants(actor, input)
                        : permissions.putGrant(actor, input));
    }

    @DeleteMapping("/grants/{id}")
    public Map<String,Object> revoke(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                     @RequestHeader(value="Idempotency-Key", required=false) String key) {
        Map<String,Object> body = Map.of("id", id);
        return writes.run(actor, key, "DELETE /crm/grants/" + id, body, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> permissions.requireFounder(actor),
                () -> permissions.revokeGrant(actor, id));
    }

    @GetMapping("/customers")
    public Map<String,Object> customers(@RequestAttribute("actor") Actor actor,
                                        @RequestParam Map<String,String> filters) {
        return crm.customers(actor, filters);
    }

    @GetMapping("/customers/{id}")
    public Map<String,Object> customer(@RequestAttribute("actor") Actor actor, @PathVariable String id) {
        return crm.customer(actor, id);
    }

    @GetMapping("/customers/{id}/tasks")
    public Map<String,Object> customerTasks(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                            @RequestParam Map<String,String> filters) {
        return taskQuery.customerTasks(actor, id, filters);
    }

    @GetMapping("/customers/{id}/tasks/{taskId}")
    public Map<String,Object> customerTask(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                           @PathVariable String taskId) {
        return taskQuery.customerTask(actor, id, taskId);
    }

    @GetMapping("/customers/{id}/follow-ups")
    public Map<String,Object> followUps(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                         @RequestParam(required=false) String limit,
                                         @RequestParam(required=false) String offset) {
        return followUps.list(actor, id, limit, offset);
    }

    @PostMapping("/customers/{id}/follow-ups")
    public Map<String,Object> addFollowUp(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                           @RequestHeader(value="Idempotency-Key", required=false) String key,
                                           @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /crm/customers/" + id + "/follow-ups", input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> followUps.requireCreate(actor, id),
                () -> followUps.create(actor, id, input));
    }

    @PostMapping("/customers")
    public Map<String,Object> createCustomer(@RequestAttribute("actor") Actor actor,
                                             @RequestHeader(value="Idempotency-Key", required=false) String key,
                                             @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /crm/customers", input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireCreateCustomerAuthority(actor),
                () -> crm.createCustomer(actor, input));
    }

    @PatchMapping("/customers/{id}")
    public Map<String,Object> updateCustomer(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                             @RequestHeader(value="Idempotency-Key", required=false) String key,
                                             @RequestHeader(value="If-Match", required=false) String match,
                                             @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PATCH /crm/customers/" + id, input, match,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireAnyCustomerAuthority(actor, id),
                () -> crm.updateCustomer(actor, id, match, input));
    }

    @PostMapping("/customers/{customerId}/contacts")
    public Map<String,Object> createContact(@RequestAttribute("actor") Actor actor, @PathVariable String customerId,
                                            @RequestHeader(value="Idempotency-Key", required=false) String key,
                                            @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /crm/customers/" + customerId + "/contacts", input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireAnyCustomerAuthority(actor, customerId),
                () -> crm.createContact(actor, customerId, input));
    }

    @PatchMapping("/contacts/{contactId}")
    public Map<String,Object> updateContact(@RequestAttribute("actor") Actor actor, @PathVariable String contactId,
                                            @RequestHeader(value="Idempotency-Key", required=false) String key,
                                            @RequestHeader(value="If-Match", required=false) String match,
                                            @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PATCH /crm/contacts/" + contactId, input, match,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireContactAuthority(actor, contactId),
                () -> crm.updateContact(actor, contactId, match, input));
    }

    @DeleteMapping("/contacts/{contactId}")
    public Map<String,Object> deleteContact(@RequestAttribute("actor") Actor actor, @PathVariable String contactId,
                                            @RequestHeader(value="Idempotency-Key", required=false) String key) {
        Map<String,Object> body = Map.of("contactId", contactId);
        return writes.run(actor, key, "DELETE /crm/contacts/" + contactId, body, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireContactAuthority(actor, contactId),
                () -> crm.deleteContact(actor, contactId));
    }
}
