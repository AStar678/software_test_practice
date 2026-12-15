package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.ModuleWrites;
import org.springframework.web.bind.annotation.*;

import java.util.Map;

/** Customer-management backend: field grants, profile, source cards and membership fulfillment. */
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

    @GetMapping("/customers/{id}/audit")
    public Map<String,Object> audit(@RequestAttribute("actor") Actor actor, @PathVariable String id) {
        return crm.audit(actor, id);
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

    @PutMapping("/customers/{customerId}/sources/{sourceKey}")
    public Map<String,Object> putSourceCard(@RequestAttribute("actor") Actor actor, @PathVariable String customerId,
                                            @PathVariable String sourceKey,
                                            @RequestHeader(value="Idempotency-Key", required=false) String key,
                                            @RequestHeader(value="If-Match", required=false) String match,
                                            @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PUT /crm/customers/" + customerId + "/sources/" + sourceKey, input, match,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireAnyCustomerAuthority(actor, customerId),
                () -> crm.putSourceCard(actor, customerId, sourceKey, match, input));
    }

    @PostMapping("/customers/{customerId}/sources/{sourceKey}/details")
    public Map<String,Object> createDetail(@RequestAttribute("actor") Actor actor, @PathVariable String customerId,
                                           @PathVariable String sourceKey,
                                           @RequestHeader(value="Idempotency-Key", required=false) String key,
                                           @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /crm/customers/" + customerId + "/sources/" + sourceKey + "/details",
                input, null, ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireAnyCustomerAuthority(actor, customerId),
                () -> crm.createDetail(actor, customerId, sourceKey, input));
    }

    @PatchMapping("/source-details/{detailId}")
    public Map<String,Object> updateDetail(@RequestAttribute("actor") Actor actor, @PathVariable String detailId,
                                           @RequestHeader(value="Idempotency-Key", required=false) String key,
                                           @RequestHeader(value="If-Match", required=false) String match,
                                           @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PATCH /crm/source-details/" + detailId, input, match,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireDetailAuthority(actor, detailId),
                () -> crm.updateDetail(actor, detailId, match, input));
    }

    @DeleteMapping("/source-details/{detailId}")
    public Map<String,Object> deleteDetail(@RequestAttribute("actor") Actor actor, @PathVariable String detailId,
                                           @RequestHeader(value="Idempotency-Key", required=false) String key) {
        Map<String,Object> body = Map.of("detailId", detailId);
        return writes.run(actor, key, "DELETE /crm/source-details/" + detailId, body, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireDetailAuthority(actor, detailId),
                () -> crm.deleteDetail(actor, detailId));
    }

    @PostMapping("/customers/{customerId}/memberships")
    public Map<String,Object> createMembership(@RequestAttribute("actor") Actor actor, @PathVariable String customerId,
                                               @RequestHeader(value="Idempotency-Key", required=false) String key,
                                               @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /crm/customers/" + customerId + "/memberships", input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireAnyCustomerAuthority(actor, customerId),
                () -> crm.createMembership(actor, customerId, input));
    }

    @PatchMapping("/memberships/{id}")
    public Map<String,Object> updateMembership(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                               @RequestHeader(value="Idempotency-Key", required=false) String key,
                                               @RequestHeader(value="If-Match", required=false) String match,
                                               @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PATCH /crm/memberships/" + id, input, match,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireMembershipAuthority(actor, id),
                () -> crm.updateMembership(actor, id, match, input));
    }

    @DeleteMapping("/memberships/{id}")
    public Map<String,Object> deleteMembership(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                               @RequestHeader(value="Idempotency-Key", required=false) String key) {
        Map<String,Object> body = Map.of("membershipId", id);
        return writes.run(actor, key, "DELETE /crm/memberships/" + id, body, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireMembershipAuthority(actor, id),
                () -> crm.deleteMembership(actor, id));
    }

    @PostMapping("/memberships/{id}/benefits")
    public Map<String,Object> addBenefit(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                         @RequestHeader(value="Idempotency-Key", required=false) String key,
                                         @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /crm/memberships/" + id + "/benefits", input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireMembershipAuthority(actor, id),
                () -> crm.addBenefit(actor, id, input));
    }

    @DeleteMapping("/benefits/{id}")
    public Map<String,Object> deleteBenefit(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                            @RequestHeader(value="Idempotency-Key", required=false) String key) {
        Map<String,Object> body = Map.of("benefitId", id);
        return writes.run(actor, key, "DELETE /crm/benefits/" + id, body, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireBenefitAuthority(actor, id),
                () -> crm.deleteBenefit(actor, id));
    }

    @PostMapping("/benefits/{id}/fulfillments")
    public Map<String,Object> fulfill(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                      @RequestHeader(value="Idempotency-Key", required=false) String key,
                                      @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /crm/benefits/" + id + "/fulfillments", input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> crm.requireBenefitAuthority(actor, id),
                () -> crm.fulfillBenefit(actor, id, input));
    }
}
