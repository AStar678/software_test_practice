package cn.pandora.feishu;
import cn.pandora.auth.Actor;
import org.springframework.web.bind.annotation.*;
import java.util.Map;

@RestController
@RequestMapping("/api/v1/hr/contracts/feishu")
public class ContractFeishuController {
    private final ContractFeishuService service;
    public ContractFeishuController(ContractFeishuService service){this.service=service;}
    @GetMapping public Map<String,Object> status(@RequestAttribute("actor") Actor actor){return service.status(actor);}
    @PostMapping("/preview") public Map<String,Object> preview(@RequestAttribute("actor") Actor actor){return service.manualPreview(actor);}
    @PostMapping("/scan") public Map<String,Object> scan(@RequestAttribute("actor") Actor actor,@RequestBody(required=false) Map<String,String> body){return service.scan(actor,body==null?null:body.get("confirmationId"));}
    @PutMapping("/bindings/{employeeId}") public Map<String,Object> bind(@RequestAttribute("actor") Actor actor,
            @PathVariable String employeeId,@RequestBody Map<String,String> input){return service.bind(actor,employeeId,input.get("openId"));}
    @DeleteMapping("/bindings/{employeeId}") public Map<String,Object> unbind(@RequestAttribute("actor") Actor actor,@PathVariable String employeeId){return service.unbind(actor,employeeId);}
}
