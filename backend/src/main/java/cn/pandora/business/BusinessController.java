package cn.pandora.business;

import cn.pandora.auth.Actor;
import cn.pandora.common.ModuleWrites;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/v1/business")
public class BusinessController {
    private final BusinessService business;
    private final BusinessPermissions permissions;
    private final ModuleWrites writes;

    public BusinessController(BusinessService business, BusinessPermissions permissions, ModuleWrites writes) {
        this.business = business;
        this.permissions = permissions;
        this.writes = writes;
    }

    @GetMapping("/permissions")
    public Map<String,Object> permissions(@RequestAttribute("actor") Actor actor) {
        return business.summary(actor);
    }

    @GetMapping("/grants")
    public Map<String,Object> grants(@RequestAttribute("actor") Actor actor) {
        return permissions.grants(actor);
    }

    @PutMapping("/grants/{employeeId}/{permission}")
    public Map<String,Object> grant(@RequestAttribute("actor") Actor actor, @PathVariable String employeeId,
                                    @PathVariable String permission,
                                    @RequestHeader(value="Idempotency-Key", required=false) String key,
                                    @RequestBody Map<String,Object> input) {
        String scopeType = input.get("scopeType") instanceof String value ? value : "all";
        List<String> customerIds = input.get("customerIds") instanceof List<?> values
                ? values.stream().map(String::valueOf).toList() : List.of();
        return writes.run(actor, key, "PUT /business/grants/" + employeeId + "/" + permission, input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> permissions.requireFounder(actor),
                () -> permissions.putGrant(actor, employeeId, permission, scopeType, customerIds));
    }

    @DeleteMapping("/grants/{employeeId}/{permission}")
    public Map<String,Object> revoke(@RequestAttribute("actor") Actor actor, @PathVariable String employeeId,
                                     @PathVariable String permission,
                                     @RequestHeader(value="Idempotency-Key", required=false) String key) {
        Map<String,Object> body = Map.of("employeeId", employeeId, "permission", permission);
        return writes.run(actor, key, "DELETE /business/grants/" + employeeId + "/" + permission, body, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> permissions.requireFounder(actor),
                () -> permissions.revokeGrant(actor, employeeId, permission));
    }

    @GetMapping("/customers")
    public Map<String,Object> customers(@RequestAttribute("actor") Actor actor, @RequestParam Map<String,String> filters) {
        return business.customers(actor, filters);
    }

    @GetMapping("/customers/{id}")
    public Map<String,Object> customer(@RequestAttribute("actor") Actor actor, @PathVariable String id) {
        return business.customer(actor, id);
    }

    @PostMapping("/customers")
    public Map<String,Object> createCustomer(@RequestAttribute("actor") Actor actor,
                                             @RequestHeader(value="Idempotency-Key", required=false) String key,
                                             @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /business/customers", input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> business.requireCustomerCreate(actor),
                () -> business.createCustomer(actor, input));
    }

    @PatchMapping("/customers/{id}")
    public Map<String,Object> updateCustomer(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                             @RequestHeader(value="Idempotency-Key", required=false) String key,
                                             @RequestHeader(value="If-Match", required=false) String match,
                                             @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PATCH /business/customers/" + id, input, match,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> business.requireCustomerWrite(actor, id),
                () -> business.updateCustomer(actor, id, match, input));
    }

    @PostMapping("/customers/{customerId}/contacts")
    public Map<String,Object> createContact(@RequestAttribute("actor") Actor actor, @PathVariable String customerId,
                                            @RequestHeader(value="Idempotency-Key", required=false) String key,
                                            @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /business/customers/" + customerId + "/contacts", input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> business.requireCustomerWrite(actor, customerId),
                () -> business.createContact(actor, customerId, input));
    }

    @PatchMapping("/customers/{customerId}/contacts/{contactId}")
    public Map<String,Object> updateContact(@RequestAttribute("actor") Actor actor, @PathVariable String customerId,
                                            @PathVariable String contactId,
                                            @RequestHeader(value="Idempotency-Key", required=false) String key,
                                            @RequestHeader(value="If-Match", required=false) String match,
                                            @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PATCH /business/customers/" + customerId + "/contacts/" + contactId,
                input, match, ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> business.requireCustomerWrite(actor, customerId),
                () -> business.updateContact(actor, customerId, contactId, match, input));
    }

    @DeleteMapping("/customers/{customerId}/contacts/{contactId}")
    public Map<String,Object> deleteContact(@RequestAttribute("actor") Actor actor, @PathVariable String customerId,
                                            @PathVariable String contactId,
                                            @RequestHeader(value="Idempotency-Key", required=false) String key) {
        Map<String,Object> body = Map.of("customerId", customerId, "contactId", contactId);
        return writes.run(actor, key, "DELETE /business/customers/" + customerId + "/contacts/" + contactId,
                body, null, ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> business.requireCustomerWrite(actor, customerId),
                () -> business.deleteContact(actor, customerId, contactId));
    }

    @PostMapping("/customers/{customerId}/memberships")
    public Map<String,Object> createMembership(@RequestAttribute("actor") Actor actor, @PathVariable String customerId,
                                               @RequestHeader(value="Idempotency-Key", required=false) String key,
                                               @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /business/customers/" + customerId + "/memberships", input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> business.requireCustomerWrite(actor, customerId),
                () -> business.createMembership(actor, customerId, input));
    }

    @PatchMapping("/memberships/{id}")
    public Map<String,Object> updateMembership(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                               @RequestHeader(value="Idempotency-Key", required=false) String key,
                                               @RequestHeader(value="If-Match", required=false) String match,
                                               @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PATCH /business/memberships/" + id, input, match,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> business.requireMembershipWrite(actor, id),
                () -> business.updateMembership(actor, id, match, input));
    }

    @PostMapping("/memberships/{id}/benefits")
    public Map<String,Object> addBenefit(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                         @RequestHeader(value="Idempotency-Key", required=false) String key,
                                         @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /business/memberships/" + id + "/benefits", input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> business.requireMembershipWrite(actor, id),
                () -> business.addBenefit(actor, id, input));
    }

    @PostMapping("/benefits/{id}/fulfillments")
    public Map<String,Object> fulfill(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                      @RequestHeader(value="Idempotency-Key", required=false) String key,
                                      @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /business/benefits/" + id + "/fulfillments", input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> business.requireBenefitWrite(actor, id),
                () -> business.fulfillBenefit(actor, id, input));
    }

    @GetMapping("/business-records")
    public Map<String,Object> businessRecords(@RequestAttribute("actor") Actor actor, @RequestParam Map<String,String> filters) {
        return business.businessRecords(actor, filters);
    }

    @GetMapping("/business-records/{id}")
    public Map<String,Object> businessRecord(@RequestAttribute("actor") Actor actor, @PathVariable String id) {
        return business.businessRecord(actor, id);
    }

    @PostMapping("/business-records")
    public Map<String,Object> createBusinessRecord(@RequestAttribute("actor") Actor actor,
                                                   @RequestHeader(value="Idempotency-Key", required=false) String key,
                                                   @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "POST /business/business-records", input, null,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> business.requireBusinessCreate(actor, input),
                () -> business.createBusinessRecord(actor, input));
    }

    @PatchMapping("/business-records/{id}")
    public Map<String,Object> updateBusinessRecord(@RequestAttribute("actor") Actor actor, @PathVariable String id,
                                                   @RequestHeader(value="Idempotency-Key", required=false) String key,
                                                   @RequestHeader(value="If-Match", required=false) String match,
                                                   @RequestBody Map<String,Object> input) {
        return writes.run(actor, key, "PATCH /business/business-records/" + id, input, match,
                ModuleWrites.Module.CUSTOMER_BUSINESS,
                () -> business.requireBusinessUpdate(actor, id, input),
                () -> business.updateBusinessRecord(actor, id, match, input));
    }

    @GetMapping("/candidates")
    public Map<String,Object> candidates(@RequestAttribute("actor") Actor actor, @RequestParam Map<String,String> filters) {
        return business.candidates(actor, filters);
    }

    @GetMapping("/employee-stats")
    public Map<String,Object> employeeStats(@RequestAttribute("actor") Actor actor, @RequestParam Map<String,String> filters) {
        return business.employeeStats(actor, filters);
    }
}
