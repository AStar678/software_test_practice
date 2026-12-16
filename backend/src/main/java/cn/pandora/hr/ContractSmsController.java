package cn.pandora.hr;

import cn.pandora.auth.Actor;
import org.springframework.web.bind.annotation.*;
import java.util.Map;

@RestController
@RequestMapping("/api/v1/hr/contracts/sms")
public class ContractSmsController {
    private final ContractSmsService service;
    public ContractSmsController(ContractSmsService service) { this.service=service; }
    @GetMapping
    public Map<String,Object> status(@RequestAttribute("actor") Actor actor) { return service.status(actor); }
    @PostMapping("/preview")
    public Map<String,Object> preview(@RequestAttribute("actor") Actor actor) { return service.manualPreview(actor); }
    @PostMapping("/scan")
    public Map<String,Object> scan(@RequestAttribute("actor") Actor actor,@RequestBody(required=false) Map<String,String> body) {
        return service.scan(actor,body==null?null:body.get("confirmationId"));
    }
}
