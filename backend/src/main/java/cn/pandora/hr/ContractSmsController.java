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
    @PostMapping("/scan")
    public Map<String,Object> scan(@RequestAttribute("actor") Actor actor) { return service.scan(actor); }
}
