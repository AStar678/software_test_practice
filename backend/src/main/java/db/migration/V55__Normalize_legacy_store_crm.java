package db.migration;

import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.flywaydb.core.api.migration.BaseJavaMigration;
import org.flywaydb.core.api.migration.Context;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

/**
 * Normalize historical "商城" numbered sources into the fixed store model before retiring every
 * other source. Existing customer, contact, task and follow-up ids are never rewritten. Order
 * details are keyed by the store order number and duplicate details for the same customer collapse
 * to one survivor with merged, non-conflicting values.
 */
public class V55__Normalize_legacy_store_crm extends BaseJavaMigration {
    private static final ObjectMapper JSON = new ObjectMapper();

    private static final Map<String, String> CANONICAL_HEADERS = new LinkedHashMap<>();
    private static final Set<String> CANONICAL_KEYS = new LinkedHashSet<>();
    private static final Set<String> SUMMARY_KEYS = Set.of(
            "member_expiry", "member_note", "member_saved", "activity_count", "no_win_count");
    private static final Set<String> ORDER_KEYS = Set.of(
            "order_no", "receiver_name", "phone", "address", "transaction_no", "express_company",
            "express_no", "goods_info", "order_amount", "paid_amount", "order_status", "ordered_at",
            "pay_status");

    static {
        canonical("serial_no", "序号");
        canonical("user_name", "用户名称");
        canonical("member_expiry", "会员到期日");
        canonical("member_note", "会员备注");
        canonical("member_saved", "会员权益已省金额");
        canonical("activity_count", "活动参与次数");
        canonical("no_win_count", "未中奖次数");
        canonical("last_activity_date", "最近活动日期");
        canonical("order_no", "订单编号");
        canonical("receiver_name", "收货人");
        canonical("phone", "手机号");
        canonical("address", "收货地址");
        canonical("transaction_no", "交易单号");
        canonical("express_company", "快递公司");
        canonical("express_no", "快递单号");
        canonical("goods_info", "商品信息");
        canonical("order_amount", "订单金额");
        canonical("paid_amount", "实付金额");
        canonical("order_status", "订单状态");
        canonical("ordered_at", "下单时间");
        canonical("pay_status", "支付状态");
        canonical("record_title", "历史业务标题");
        canonical("record_date", "历史业务日期");
        canonical("record_status", "历史业务状态");
    }

    private static void canonical(String key, String header) {
        CANONICAL_KEYS.add(key);
        CANONICAL_HEADERS.put(header, key);
    }

    @Override
    public void migrate(Context context) throws Exception {
        Connection connection = context.getConnection();
        ensureStoreSource(connection);
        try (PreparedStatement organizations = connection.prepareStatement("SELECT id FROM organizations")) {
            try (ResultSet rows = organizations.executeQuery()) {
                while (rows.next()) normalizeOrganization(connection, rows.getString(1));
            }
        }
    }

    private void ensureStoreSource(Connection connection) throws SQLException {
        update(connection, "INSERT IGNORE INTO customer_sources(source_key,name,display_order,active,row_version) "
                + "VALUES('store','商城',10,1,1)");
        update(connection, "UPDATE customer_sources SET name='商城',active=1 WHERE source_key='store'");
        update(connection, "INSERT IGNORE INTO organization_customer_sources(organization_id,source_key,display_name) "
                + "SELECT o.id,'store','商城' FROM organizations o");
    }

    private void normalizeOrganization(Connection connection, String organizationId) throws Exception {
        List<String> candidates = candidateSources(connection, organizationId);
        Map<String, Map<String, String>> fieldMaps = new HashMap<>();
        for (String sourceKey : candidates) fieldMaps.put(sourceKey, fieldMap(connection, sourceKey));

        normalizeGrants(connection, organizationId, candidates, fieldMaps);
        normalizeAliases(connection, organizationId, candidates);
        normalizeCards(connection, organizationId, candidates, fieldMaps);
        for (String sourceKey : candidates) {
            if ("store".equals(sourceKey)) continue;
            update(connection, "UPDATE crm_import_batches SET source_key='store' "
                    + "WHERE organization_id=? AND source_key=?", organizationId, sourceKey);
        }
    }

    private List<String> candidateSources(Connection connection, String organizationId) throws SQLException {
        LinkedHashSet<String> result = new LinkedHashSet<>();
        result.add("store");
        String sql = "SELECT DISTINCT os.source_key FROM organization_customer_sources os "
                + "JOIN customer_sources s ON s.source_key=os.source_key WHERE os.organization_id=? "
                + "AND (os.display_name='商城' OR s.name='商城') ORDER BY os.source_key";
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            statement.setString(1, organizationId);
            try (ResultSet rows = statement.executeQuery()) {
                while (rows.next()) result.add(rows.getString(1));
            }
        }
        return new ArrayList<>(result);
    }

    private Map<String, String> fieldMap(Connection connection, String sourceKey) throws SQLException {
        Map<String, String> result = new HashMap<>();
        String sql = "SELECT field_key,header_name FROM customer_source_fields WHERE source_key=?";
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            statement.setString(1, sourceKey);
            try (ResultSet rows = statement.executeQuery()) {
                while (rows.next()) {
                    String oldKey = rows.getString(1);
                    String header = rows.getString(2);
                    if (CANONICAL_KEYS.contains(oldKey)) result.put(oldKey, oldKey);
                    else if (header != null && CANONICAL_HEADERS.containsKey(header.strip()))
                        result.put(oldKey, CANONICAL_HEADERS.get(header.strip()));
                }
            }
        }
        return result;
    }

    private void normalizeGrants(Connection connection, String organizationId, List<String> candidates,
                                 Map<String, Map<String, String>> fieldMaps) throws SQLException {
        String in = placeholders(candidates.size());
        String sql = "SELECT id,employee_id,customer_id,source_key,field_key,action,effective_from,expires_at "
                + "FROM crm_field_grants WHERE organization_id=? AND category='source' "
                + "AND source_key IN (" + in + ") ORDER BY effective_from,id";
        List<GrantRow> rows = new ArrayList<>();
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            statement.setString(1, organizationId);
            for (int i = 0; i < candidates.size(); i++) statement.setString(i + 2, candidates.get(i));
            try (ResultSet values = statement.executeQuery()) {
                while (values.next()) {
                    rows.add(new GrantRow(values.getString("id"), values.getString("employee_id"),
                            values.getString("customer_id"), values.getString("source_key"),
                            values.getString("field_key"), values.getString("action"),
                            values.getTimestamp("effective_from"), values.getTimestamp("expires_at")));
                }
            }
        }
        Map<String, List<GrantRow>> groups = new LinkedHashMap<>();
        Map<String, String> mappedFields = new HashMap<>();
        for (GrantRow row : rows) {
            String mapped = row.fieldKey.isEmpty() ? ""
                    : fieldMaps.getOrDefault(row.sourceKey, Map.of()).get(row.fieldKey);
            if (mapped == null) continue;
            String key = row.employeeId + "\u0000" + Objects.toString(row.customerId, "")
                    + "\u0000" + row.action + "\u0000" + mapped;
            groups.computeIfAbsent(key, ignored -> new ArrayList<>()).add(row);
            mappedFields.put(key, mapped);
        }
        for (Map.Entry<String, List<GrantRow>> group : groups.entrySet()) {
            List<GrantRow> values = group.getValue();
            GrantRow survivor = values.stream().filter(row -> "store".equals(row.sourceKey)).findFirst()
                    .orElse(values.getFirst());
            Instant[] range = coverage(values);
            if (range == null) {
                survivor = preferredInterval(values);
                range = new Instant[]{survivor.effectiveFrom.toInstant(),
                        survivor.expiresAt == null ? null : survivor.expiresAt.toInstant()};
            }
            update(connection, "UPDATE crm_field_grants SET source_key='store',field_key=?,effective_from=?,"
                            + "expires_at=?,updated_at=UTC_TIMESTAMP(6),row_version=row_version+1 "
                            + "WHERE organization_id=? AND id=?",
                    mappedFields.get(group.getKey()), Timestamp.from(range[0]),
                    range[1] == null ? null : Timestamp.from(range[1]), organizationId, survivor.id);
            for (GrantRow row : values) {
                if (row.id.equals(survivor.id)) continue;
                update(connection, "DELETE FROM crm_field_grants WHERE organization_id=? AND id=?",
                        organizationId, row.id);
            }
        }
    }

    /** Return one continuous interval covering every input, or null when they have a gap. */
    private static Instant[] coverage(List<GrantRow> rows) {
        List<GrantRow> sorted = rows.stream()
                .sorted(Comparator.comparing(row -> row.effectiveFrom.toInstant())).toList();
        Instant start = sorted.getFirst().effectiveFrom.toInstant();
        Instant end = sorted.getFirst().expiresAt == null ? null : sorted.getFirst().expiresAt.toInstant();
        for (int i = 1; i < sorted.size(); i++) {
            GrantRow row = sorted.get(i);
            Instant rowStart = row.effectiveFrom.toInstant();
            if (end != null && rowStart.isAfter(end)) return null;
            Instant rowEnd = row.expiresAt == null ? null : row.expiresAt.toInstant();
            if (rowEnd == null) end = null;
            else if (end != null && rowEnd.isAfter(end)) end = rowEnd;
        }
        return new Instant[]{start, end};
    }

    /** For disjoint historical windows keep the one covering now, otherwise the longest future one. */
    private static GrantRow preferredInterval(List<GrantRow> rows) {
        Instant now = Instant.now();
        List<GrantRow> active = rows.stream().filter(row -> !row.effectiveFrom.toInstant().isAfter(now)
                && (row.expiresAt == null || row.expiresAt.toInstant().isAfter(now))).toList();
        List<GrantRow> pool = active.isEmpty() ? rows : active;
        return pool.stream().max(Comparator
                .comparing((GrantRow row) -> row.expiresAt == null ? Instant.MAX : row.expiresAt.toInstant())
                .thenComparing(row -> row.effectiveFrom.toInstant())).orElseThrow();
    }

    private void normalizeAliases(Connection connection, String organizationId, List<String> candidates)
            throws SQLException {
        String in = placeholders(candidates.size());
        String sql = "SELECT source_name,customer_id,created_by FROM crm_source_customer_aliases "
                + "WHERE organization_id=? AND source_key IN (" + in + ") ORDER BY updated_at,source_key";
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            statement.setString(1, organizationId);
            for (int i = 0; i < candidates.size(); i++) statement.setString(i + 2, candidates.get(i));
            List<String[]> rows = new ArrayList<>();
            try (ResultSet values = statement.executeQuery()) {
                while (values.next())
                    rows.add(new String[]{values.getString(1), values.getString(2), values.getString(3)});
            }
            for (String[] row : rows) {
                try (PreparedStatement insert = connection.prepareStatement(
                        "INSERT IGNORE INTO crm_source_customer_aliases(organization_id,source_key,source_name,"
                                + "customer_id,created_by) VALUES(?,'store',?,?,?)")) {
                    insert.setString(1, organizationId);
                    insert.setString(2, row[0]);
                    insert.setString(3, row[1]);
                    insert.setString(4, row[2]);
                    insert.executeUpdate();
                }
            }
        }
    }

    private void normalizeCards(Connection connection, String organizationId, List<String> candidates,
                                Map<String, Map<String, String>> fieldMaps) throws Exception {
        String in = placeholders(candidates.size());
        String cardsSql = "SELECT c.id,c.customer_id,c.source_key,c.summary_json,c.row_version,c.updated_at "
                + "FROM customer_source_cards c WHERE c.organization_id=? AND c.source_key IN (" + in + ") "
                + "ORDER BY c.customer_id,CASE WHEN c.source_key='store' THEN 0 ELSE 1 END,"
                + "c.created_at,c.id";
        Map<String, List<CardRow>> byCustomer = new LinkedHashMap<>();
        try (PreparedStatement statement = connection.prepareStatement(cardsSql)) {
            statement.setString(1, organizationId);
            for (int i = 0; i < candidates.size(); i++) statement.setString(i + 2, candidates.get(i));
            try (ResultSet rows = statement.executeQuery()) {
                while (rows.next()) {
                    CardRow card = new CardRow(rows.getString("id"), rows.getString("customer_id"),
                            rows.getString("source_key"), readMap(rows.getString("summary_json")),
                            rows.getLong("row_version"));
                    byCustomer.computeIfAbsent(card.customerId, ignored -> new ArrayList<>()).add(card);
                }
            }
        }
        for (Map.Entry<String, List<CardRow>> entry : byCustomer.entrySet()) {
            normalizeCustomerCards(connection, organizationId, entry.getKey(), entry.getValue(), fieldMaps);
        }
    }

    private void normalizeCustomerCards(Connection connection, String organizationId, String customerId,
                                        List<CardRow> cards,
                                        Map<String, Map<String, String>> fieldMaps) throws Exception {
        CardRow target = cards.getFirst();
        Map<String, Object> summary = new LinkedHashMap<>();
        for (CardRow card : cards) {
            Map<String, String> mapping = fieldMaps.getOrDefault(card.sourceKey, Map.of());
            for (Map.Entry<String, Object> value : card.summary.entrySet()) {
                String key = mapping.get(value.getKey());
                if (key != null && SUMMARY_KEYS.contains(key) && !blank(value.getValue()))
                    summary.putIfAbsent(key, value.getValue());
            }
        }
        List<DetailRow> details = new ArrayList<>();
        for (CardRow card : cards) {
            details.addAll(details(connection, organizationId, card, fieldMaps));
        }
        details.sort(Comparator.comparing((DetailRow row) -> !target.id.equals(row.cardId))
                .thenComparing((DetailRow row) -> row.updatedAt, Comparator.reverseOrder())
                .thenComparing(row -> row.id, Comparator.reverseOrder()));

        Map<String, List<DetailRow>> grouped = new LinkedHashMap<>();
        for (DetailRow detail : details) grouped.computeIfAbsent(detail.key, ignored -> new ArrayList<>()).add(detail);
        Set<String> kept = new HashSet<>();
        for (Map.Entry<String, List<DetailRow>> group : grouped.entrySet()) {
            List<DetailRow> rows = group.getValue();
            DetailRow survivor = rows.stream().filter(row -> target.id.equals(row.cardId)).findFirst()
                    .orElse(rows.getFirst());
            Map<String, Object> merged = new LinkedHashMap<>();
            rows.stream().sorted(Comparator.comparing((DetailRow row) -> !target.id.equals(row.cardId))
                            .thenComparing((DetailRow row) -> row.updatedAt, Comparator.reverseOrder())
                            .thenComparing(row -> row.id, Comparator.reverseOrder()))
                    .forEach(row -> row.data.forEach((key, value) -> {
                        if (!blank(value)) merged.putIfAbsent(key, value);
                    }));
            update(connection, "UPDATE customer_source_details SET card_id=?,detail_key=?,data_json=?,"
                            + "updated_by=COALESCE(updated_by,created_by),updated_at=UTC_TIMESTAMP(6),"
                            + "row_version=row_version+1 WHERE organization_id=? AND id=?",
                    target.id, group.getKey(), write(merged), organizationId, survivor.id);
            kept.add(survivor.id);
            for (DetailRow row : rows) {
                if (row.id.equals(survivor.id)) continue;
                update(connection, "DELETE FROM customer_source_details WHERE organization_id=? AND id=?",
                        organizationId, row.id);
            }
        }
        List<String> targetDetailIds = new ArrayList<>();
        try (PreparedStatement statement = connection.prepareStatement(
                "SELECT id FROM customer_source_details WHERE organization_id=? AND card_id=?")) {
            statement.setString(1, organizationId);
            statement.setString(2, target.id);
            try (ResultSet rows = statement.executeQuery()) {
                while (rows.next()) targetDetailIds.add(rows.getString(1));
            }
        }
        for (String id : targetDetailIds) if (!kept.contains(id))
            update(connection, "DELETE FROM customer_source_details WHERE organization_id=? AND id=?",
                    organizationId, id);
        for (CardRow card : cards) if (!card.id.equals(target.id)) {
            update(connection, "UPDATE crm_import_rows SET card_id=? WHERE organization_id=? AND card_id=?",
                    target.id, organizationId, card.id);
            update(connection, "DELETE FROM customer_source_details WHERE organization_id=? AND card_id=?",
                    organizationId, card.id);
            update(connection, "DELETE FROM customer_source_cards WHERE organization_id=? AND id=?",
                    organizationId, card.id);
        }
        update(connection, "UPDATE customer_source_cards SET source_key='store',summary_json=?,"
                        + "row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                write(summary), organizationId, target.id);
        update(connection, "UPDATE crm_import_rows SET customer_id=? WHERE organization_id=? AND card_id=?",
                customerId, organizationId, target.id);
    }

    private List<DetailRow> details(Connection connection, String organizationId, CardRow card,
                                    Map<String, Map<String, String>> fieldMaps) throws Exception {
        Map<String, String> mapping = fieldMaps.getOrDefault(card.sourceKey, Map.of());
        List<DetailRow> result = new ArrayList<>();
        String sql = "SELECT id,detail_key,data_json,updated_at FROM customer_source_details "
                + "WHERE organization_id=? AND card_id=? AND deleted_at IS NULL";
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            statement.setString(1, organizationId);
            statement.setString(2, card.id);
            try (ResultSet rows = statement.executeQuery()) {
                while (rows.next()) {
                    Map<String, Object> data = new LinkedHashMap<>();
                    for (Map.Entry<String, Object> value : readMap(rows.getString("data_json")).entrySet()) {
                        String key = CANONICAL_KEYS.contains(value.getKey())
                                ? value.getKey() : mapping.get(value.getKey());
                        if (key != null) data.put(key, value.getValue());
                    }
                    boolean orderLike = data.keySet().stream().anyMatch(ORDER_KEYS::contains);
                    if (!orderLike && data.isEmpty()) continue;
                    String key = rows.getString("detail_key");
                    Object order = data.get("order_no");
                    if (!blank(order)) {
                        String orderNo = String.valueOf(order).strip();
                        if (!orderNo.isEmpty() && orderNo.length() <= 120) key = orderNo;
                    }
                    Timestamp updated = rows.getTimestamp("updated_at");
                    result.add(new DetailRow(rows.getString("id"), card.id, key, data,
                            updated == null ? 0L : updated.getTime()));
                }
            }
        }
        return result;
    }

    private static Map<String, Object> readMap(String json) throws Exception {
        if (json == null || json.isBlank()) return new LinkedHashMap<>();
        return JSON.readValue(json, new TypeReference<LinkedHashMap<String, Object>>() { });
    }

    private static String write(Map<String, Object> value) throws Exception {
        return JSON.writeValueAsString(value);
    }

    private static boolean blank(Object value) {
        return value == null || String.valueOf(value).isBlank();
    }

    private static String placeholders(int count) {
        return String.join(",", java.util.Collections.nCopies(count, "?"));
    }

    private static int update(Connection connection, String sql, Object... args) throws SQLException {
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            bind(statement, args);
            return statement.executeUpdate();
        }
    }

    private static void bind(PreparedStatement statement, Object... args) throws SQLException {
        for (int i = 0; i < args.length; i++) statement.setObject(i + 1, args[i]);
    }

    private record GrantRow(String id, String employeeId, String customerId, String sourceKey,
                            String fieldKey, String action, Timestamp effectiveFrom, Timestamp expiresAt) {}

    private record CardRow(String id, String customerId, String sourceKey,
                           Map<String, Object> summary, long rowVersion) {}

    private record DetailRow(String id, String cardId, String key, Map<String, Object> data,
                             long updatedAt) {}
}
