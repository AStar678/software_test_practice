package cn.pandora.feishu;
import org.slf4j.*;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
@Component
public class ContractFeishuScheduler {
    private static final Logger log=LoggerFactory.getLogger(ContractFeishuScheduler.class);
    private final ContractFeishuService service;
    public ContractFeishuScheduler(ContractFeishuService service){this.service=service;}
    @Scheduled(fixedDelay=60000,initialDelay=20000) public void scan(){try{service.scanAll();}catch(Exception e){log.error("Feishu contract scan failed",e);}}
    @Scheduled(fixedDelay=5000,initialDelay=25000) public void dispatch(){try{service.dispatch();}catch(Exception e){log.error("Feishu contract dispatch failed",e);}}
}
