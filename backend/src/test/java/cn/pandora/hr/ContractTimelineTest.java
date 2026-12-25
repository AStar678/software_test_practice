package cn.pandora.hr;

import java.time.LocalDate;
import java.util.*;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class ContractTimelineTest {
    private ContractTimeline contract(String id,String start,Map<?,?>... terms) {
        return ContractTimeline.of(Map.of("id",id,"startDate",start,"terms",List.of(terms)));
    }
    @Test void inclusiveYearBoundaryAndFutureAgreement() {
        var a=contract("a","2026-12-01",Map.of("effectiveDate","2026-12-01","endDate","2026-12-29"),
                Map.of("effectiveDate","2026-12-25","endDate","2026-12-31"));
        var b=contract("b","2026-12-31",Map.of("effectiveDate","2026-12-31"));
        var c=contract("c","2027-01-01",Map.of("effectiveDate","2027-01-01"));
        assertEquals(c.start(),a.nextStart());
        assertEquals(1,ContractTimeline.conflicts(List.of(a,b)).size());
        assertTrue(ContractTimeline.conflicts(List.of(a,c)).isEmpty());
        assertTrue(c.covers(LocalDate.of(2099,1,1)));
        assertNull(c.nextStart());
    }
    @Test void terminationWinsOverFutureVersions() {
        var a=contract("a","2026-12-01",Map.of("effectiveDate","2026-12-01"),
                Map.of("effectiveDate","2026-12-25","terminationDate","2026-12-25"),
                Map.of("effectiveDate","2027-01-01"));
        assertTrue(a.covers(LocalDate.of(2026,12,24)));
        assertFalse(a.covers(LocalDate.of(2026,12,25)));
        assertFalse(a.covers(LocalDate.of(2027,1,1)));
    }
}
