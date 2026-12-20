package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.Db;
import org.springframework.stereotype.Component;

import java.math.BigDecimal;
import java.time.Clock;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

import static cn.pandora.common.Db.s;

/**
 * The fixed, field-gated projection of store data on a customer page. Nothing is inferred from an
 * unauthorised field: every aggregate names all of its inputs and is omitted unless every input is
 * currently readable and the complete order scope can be established.
 */
@Component
public class CrmStoreSummary {
    private static final Set<String> PAID = Set.of(
            "已支付", "已付款", "支付成功", "支付完成", "已付", "paid");
    private static final Set<String> UNPAID = Set.of(
            "未支付", "待支付", "未付款", "支付失败", "已退款", "已取消", "退款成功",
            "unpaid", "pending", "failed", "refunded", "cancelled", "canceled");
    private static final Set<String> ORDER_DATA_FIELDS = Set.of(
            "order_no", "receiver_name", "phone", "address", "transaction_no", "express_company",
            "express_no", "goods_info", "order_amount", "paid_amount", "order_status", "ordered_at",
            "pay_status");

    private final Db db;
    private final CrmPermissions permissions;
    private final Clock clock;

    public CrmStoreSummary(Db db, CrmPermissions permissions, Clock clock) {
        this.db = db;
        this.permissions = permissions;
        this.clock = clock;
    }

    public List<String> readableFields(Actor actor, String customerId) {
        Set<String> read = permissions.readableFields(actor, customerId, CrmPermissions.SOURCE,
                CrmCatalog.STORE);
        if (read == null) return CrmCatalog.GRANTABLE_STORE_FIELDS;
        return CrmCatalog.GRANTABLE_STORE_FIELDS.stream().filter(read::contains).toList();
    }

    public Map<String,Object> project(Actor actor, String customerId) {
        Set<String> read = permissions.readableFields(actor, customerId, CrmPermissions.SOURCE,
                CrmCatalog.STORE);
        boolean all = read == null;
        Map<String,Object> result = new LinkedHashMap<>();
        var card = db.find("SELECT id,summary_json FROM customer_source_cards WHERE organization_id=? "
                        + "AND customer_id=? AND source_key='store'",
                actor.organizationId(), customerId);
        Map<String,Object> summary = card == null ? Map.of() : db.parse(s(card, "summaryJson"));
        if (can(read, all, "member_expiry")) {
            Object expiry = summary.get("member_expiry");
            result.put("memberExpiry", blank(expiry) ? null : expiry);
            LocalDate date = date(expiry);
            if (date != null) result.put("membershipStatus", today(actor).isAfter(date) ? "expired" : "active");
        }
        if (can(read, all, "member_note"))
            result.put("memberNote", summary.get("member_note"));
        if (can(read, all, "member_saved")) {
            BigDecimal value = amount(summary.get("member_saved"));
            result.put("memberSaved", value == null ? summary.get("member_saved")
                    : value.setScale(2).toPlainString());
        }
        if (can(read, all, "activity_count"))
            result.put("activityCount", summary.get("activity_count"));
        if (can(read, all, "no_win_count"))
            result.put("noWinCount", summary.get("no_win_count"));

        if (card == null) return result;
        List<Order> orders = orders(actor.organizationId(), s(card, "id"));
        Scope scope = scope(orders);
        if (scope.valid() && can(read, all, "order_no") && can(read, all, "pay_status")) {
            boolean statusesKnown = orders.stream().allMatch(order -> payment(order) != null);
            if (statusesKnown) {
                long count = orders.stream().filter(order -> payment(order) == Payment.PAID).count();
                result.put("paidOrderCount", count);
                if (can(read, all, "paid_amount")) {
                    BigDecimal total = BigDecimal.ZERO;
                    boolean valid = true;
                    for (var order : orders) {
                        if (payment(order) != Payment.PAID) continue;
                        BigDecimal amount = amount(order.data().get("paid_amount"));
                        if (amount == null) { valid = false; break; }
                        total = total.add(amount);
                    }
                    if (valid) result.put("paidTotal", total.setScale(2).toPlainString());
                }
            }
        }
        if (scope.valid() && can(read, all, "order_no") && can(read, all, "ordered_at")) {
            if (scope.timesKnown()) {
                result.put("latestOrderAt", scope.latest() == null ? null
                        : scope.latest().data().get("ordered_at"));
                if (scope.latest() != null) {
                    Map<String,Object> latest = new LinkedHashMap<>();
                    if (can(read, all, "goods_info"))
                        latest.put("goodsInfo", scope.latest().data().get("goods_info"));
                    if (can(read, all, "paid_amount")) {
                        BigDecimal value = amount(scope.latest().data().get("paid_amount"));
                        latest.put("paidAmount", value == null ? scope.latest().data().get("paid_amount")
                                : value.setScale(2).toPlainString());
                    }
                    if (can(read, all, "order_status"))
                        latest.put("orderStatus", scope.latest().data().get("order_status"));
                    if (!latest.isEmpty()) result.put("latestOrder", latest);
                }
            }
        }
        return result;
    }

    /** Returns null when the order scope is incomplete, otherwise the latest stable order or none. */
    private List<Order> orders(String organizationId, String cardId) {
        List<Order> result = new ArrayList<>();
        for (var row : db.list("SELECT id,data_json,updated_at FROM customer_source_details "
                        + "WHERE organization_id=? AND card_id=? AND deleted_at IS NULL ORDER BY id",
                organizationId, cardId)) {
            Map<String,Object> data = db.parse(s(row, "dataJson"));
            if (data.keySet().stream().noneMatch(ORDER_DATA_FIELDS::contains)) continue;
            String orderNo = text(data.get("order_no"));
            if (orderNo == null) return List.of(new Order("", Map.of("__invalid_scope__", true), 0));
            long updatedAt = 0L;
            try {
                if (s(row, "updatedAt") != null)
                    updatedAt = java.time.Instant.parse(s(row, "updatedAt")).toEpochMilli();
            } catch (DateTimeParseException ignored) {
                // A missing timestamp only makes duplicate survivor choice deterministic by id.
            }
            Order candidate = new Order(orderNo, data, updatedAt);
            int existing = indexOf(result, orderNo);
            if (existing < 0) result.add(candidate);
            else if (candidate.updatedAt() > result.get(existing).updatedAt()
                    || candidate.updatedAt() == result.get(existing).updatedAt()
                    && candidate.id().compareTo(result.get(existing).id()) > 0)
                result.set(existing, candidate);
        }
        return result;
    }

    private record Order(String id, Map<String,Object> data, long updatedAt) {}

    private record Scope(boolean valid, boolean timesKnown, Order latest) {}

    private Scope scope(List<Order> orders) {
        if (orders.size() == 1 && orders.getFirst().data().containsKey("__invalid_scope__"))
            return new Scope(false, false, null);
        boolean timesKnown = true;
        Order latest = null;
        for (var order : orders) {
            if (instant(order.data().get("ordered_at")) == null) {
                timesKnown = false;
                continue;
            }
            if (latest == null || compareRecency(order, latest) > 0) latest = order;
        }
        return new Scope(true, timesKnown, latest);
    }

    private static int compareRecency(Order left, Order right) {
        int value = instant(left.data().get("ordered_at")).compareTo(instant(right.data().get("ordered_at")));
        if (value != 0) return value;
        return left.id().compareTo(right.id());
    }

    private static int indexOf(List<Order> orders, String orderNo) {
        for (int i = 0; i < orders.size(); i++) if (orders.get(i).id().equals(orderNo)) return i;
        return -1;
    }

    private enum Payment { PAID, UNPAID }

    private static Payment payment(Order order) {
        String status = text(order.data().get("pay_status"));
        if (status == null) return null;
        String key = status.toLowerCase(Locale.ROOT);
        if (PAID.contains(key)) return Payment.PAID;
        if (UNPAID.contains(key)) return Payment.UNPAID;
        return null;
    }

    private static BigDecimal amount(Object value) {
        String text = text(value);
        if (text == null) return null;
        try {
            BigDecimal amount = new BigDecimal(text.replace(",", ""));
            return amount.signum() < 0 || amount.stripTrailingZeros().scale() > 2 ? null : amount;
        } catch (NumberFormatException error) {
            return null;
        }
    }

    private static LocalDate date(Object value) {
        String text = text(value);
        if (text == null) return null;
        try {
            return LocalDate.parse(text.length() > 10 ? text.substring(0, 10) : text);
        } catch (DateTimeParseException error) {
            return null;
        }
    }

    private static LocalDateTime instant(Object value) {
        String text = text(value);
        if (text == null) return null;
        try {
            return OffsetDateTime.parse(text).toLocalDateTime();
        } catch (DateTimeParseException ignored) {
            try {
                return LocalDateTime.parse(text);
            } catch (DateTimeParseException error) {
                return null;
            }
        }
    }

    private LocalDate today(Actor actor) {
        String zone = s(db.one("SELECT time_zone FROM organizations WHERE id=?", actor.organizationId()), "timeZone");
        return clock.instant().atZone(ZoneId.of(zone)).toLocalDate();
    }

    private static boolean can(Set<String> read, boolean all, String key) {
        return all || read.contains(key);
    }

    private static boolean blank(Object value) {
        return value == null || String.valueOf(value).isBlank();
    }

    private static String text(Object value) {
        return blank(value) ? null : String.valueOf(value).strip();
    }
}
