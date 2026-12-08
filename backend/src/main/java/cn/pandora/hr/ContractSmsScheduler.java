package cn.pandora.hr;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

@Component
public class ContractSmsScheduler {
    private static final Logger log=LoggerFactory.getLogger(ContractSmsScheduler.class);
    private final ContractSmsService service;
    public ContractSmsScheduler(ContractSmsService service) { this.service=service; }
    @Scheduled(fixedDelayString="${pandora.hr.contract-sms-delay-ms:60000}",initialDelay=15000)
    public void scan() {
        try { service.scanAll(); }
        catch(Exception failure) { log.error("Contract SMS scan failed",failure); }
    }
}
