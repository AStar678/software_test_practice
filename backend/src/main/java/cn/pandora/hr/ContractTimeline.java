package cn.pandora.hr;

import java.time.LocalDate;
import java.util.*;
import static cn.pandora.common.Db.s;

/** Inclusive company dates. A termination caps every version, even later agreements. */
record ContractTimeline(String id, String previous, LocalDate start, LocalDate termination,
                        List<Span> spans, List<Map<String,Object>> terms, Map<String,Object> row) {
    record Span(LocalDate from, LocalDate to) {
        boolean covers(LocalDate day) { return !day.isBefore(from) && !day.isAfter(to); }
        boolean contains(Span other) { return covers(other.from) && covers(other.to); }
    }
    record Conflict(String left, String right, Span span) {}

    static LocalDate date(Map<String,Object> row, String key) {
        return row.get(key) == null ? null : LocalDate.parse(s(row,key));
    }

    @SuppressWarnings("unchecked")
    static ContractTimeline of(Map<String,Object> row) {
        var terms = (List<Map<String,Object>>) row.get("terms"); // ordered by effective_date
        var start = date(row,"startDate");
        var stop = terms.stream().map(t -> date(t,"terminationDate")).filter(Objects::nonNull)
                .min(LocalDate::compareTo).orElse(null);
        List<Span> spans = new ArrayList<>();
        for (int i=0; i<terms.size(); i++) {
            var term = terms.get(i);
            LocalDate from = Collections.max(List.of(start,date(term,"effectiveDate")));
            LocalDate to = Objects.requireNonNullElse(date(term,"endDate"),LocalDate.MAX);
            if (i+1<terms.size()) to = Collections.min(List.of(to,date(terms.get(i+1),"effectiveDate").minusDays(1)));
            if (stop!=null) to = Collections.min(List.of(to,stop.minusDays(1)));
            if (!to.isBefore(from)) spans.add(new Span(from,to));
        }
        return new ContractTimeline(s(row,"id"),s(row,"renewalOfContractId"),start,stop,spans,terms,row);
    }

    boolean covers(LocalDate day) { return spans.stream().anyMatch(span -> span.covers(day)); }

    LocalDate nextStart() {
        if (termination!=null || spans.isEmpty()) return null;
        var end = spans.getLast().to;
        return end.equals(LocalDate.MAX) ? null : end.plusDays(1);
    }

    static List<Conflict> conflicts(List<ContractTimeline> contracts) {
        List<Conflict> result = new ArrayList<>();
        for (var a : contracts) for (var b : contracts) {
            if (a.id.compareTo(b.id)>=0) continue;
            for (var x : a.spans) for (var y : b.spans) {
                var from = Collections.max(List.of(x.from,y.from));
                var to = Collections.min(List.of(x.to,y.to));
                if (from.isAfter(to)) continue;
                // Merge adjacent intersections so a version boundary alone cannot count as repair.
                if (!result.isEmpty()) {
                    var last = result.getLast();
                    if (last.left.equals(a.id) && last.right.equals(b.id) && last.span.to.equals(from.minusDays(1))) {
                        from = result.removeLast().span.from;
                    }
                }
                result.add(new Conflict(a.id,b.id,new Span(from,to)));
            }
        }
        return result;
    }
}
