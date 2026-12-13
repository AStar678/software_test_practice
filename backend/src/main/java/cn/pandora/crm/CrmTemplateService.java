package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import org.springframework.stereotype.Service;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.regex.Pattern;

import static cn.pandora.common.Db.n;
import static cn.pandora.common.Db.s;

/**
 * Founder-maintained source templates. A template names the stable source/field/detail keys and the
 * workbook headers/type/section used by import. Fields are never hard deleted: a removed field is
 * deactivated so existing grants, cards and audit rows keep their identity.
 */
@Service
public class CrmTemplateService {
    private static final Pattern SOURCE_KEY = Pattern.compile("[a-z][a-z0-9_]{0,47}");
    private static final Pattern FIELD_KEY = Pattern.compile("[a-z][a-z0-9_]{0,63}");
    private static final Set<String> TYPES = Set.of("text", "integer", "decimal", "date", "datetime", "identifier");
    private static final Set<String> SECTIONS = Set.of("summary", "detail");
    private static final Set<String> KINDS = Set.of("personal", "company");

    public record TemplateFile(byte[] content, String fileName) {}

    private final Db db;
    private final CrmPermissions permissions;
    private final CrmCatalog catalog;
    private final CrmExcelReader reader;

    public CrmTemplateService(Db db, CrmPermissions permissions, CrmCatalog catalog, CrmExcelReader reader) {
        this.db = db;
        this.permissions = permissions;
        this.catalog = catalog;
        this.reader = reader;
    }

    public Map<String,Object> list(Actor actor) {
        permissions.requireFounder(actor);
        List<Map<String,Object>> items = new ArrayList<>();
        for (var source : catalog.allSources())
            items.add(catalog.serialize(source, catalog.fieldsAny(source.key())));
        return Map.of("items", items);
    }

    public Map<String,Object> template(Actor actor, String sourceKey) {
        permissions.requireFounder(actor);
        CrmCatalog.Source source = catalog.sourceAny(sourceKey);
        if (source == null) throw notFound();
        return catalog.serialize(source, catalog.fieldsAny(source.key()));
    }

    public Map<String,Object> save(Actor actor, String sourceKey, Map<String,Object> input) {
        permissions.requireFounder(actor);
        if (sourceKey == null || !SOURCE_KEY.matcher(sourceKey).matches())
            throw invalid("来源标识只能使用小写字母、数字和下划线，且以字母开头");
        allowed(input, Set.of("name", "defaultCustomerKind", "active", "fields", "displayOrder"));
        String name = required(input.get("name"), "来源名称", 80);
        String kind = optional(input.get("defaultCustomerKind"), 12);
        if (kind != null && !KINDS.contains(kind)) throw invalid("默认客户类型无效");
        boolean active = bool(input.get("active"), true);
        if (!(input.get("fields") instanceof List<?> rawFields) || rawFields.isEmpty())
            throw invalid("请至少定义一个字段");
        if (rawFields.size() > 100) throw invalid("字段数量不能超过 100 个");
        List<FieldInput> fields = new ArrayList<>();
        Set<String> keys = new HashSet<>();
        Set<String> headers = new HashSet<>();
        for (int index = 0; index < rawFields.size(); index++) {
            Object raw = rawFields.get(index);
            if (!(raw instanceof Map<?,?> map)) throw invalid("字段定义格式不正确");
            Map<String,Object> field = new LinkedHashMap<>();
            map.forEach((key, value) -> field.put(String.valueOf(key), value));
            FieldInput parsed = field(field, index);
            if (!keys.add(parsed.key())) throw invalid("字段标识重复：" + parsed.key());
            if (!headers.add(parsed.header())) throw invalid("表头重复：" + parsed.header());
            fields.add(parsed);
        }
        FieldInput matching = fields.stream().filter(FieldInput::matchingKey).findFirst().orElse(null);
        if (fields.stream().noneMatch(FieldInput::importColumn))
            throw invalid("请至少定义一个导入列");
        long matchingCount = fields.stream().filter(FieldInput::matchingKey).count();
        if (matchingCount != 1) throw invalid("每个来源必须且只能定义一个「用户名称」匹配字段");
        if (!"用户名称".equals(matching.header())) throw invalid("匹配字段的表头必须是「用户名称」");
        if (!"summary".equals(matching.section()) || !matching.importColumn() || !matching.required())
            throw invalid("匹配字段必须是必填的摘要导入列");
        long detailKeyCount = fields.stream().filter(FieldInput::detailKey).count();
        boolean hasImportDetails = fields.stream()
                .anyMatch(field -> "detail".equals(field.section()) && field.importColumn());
        if (detailKeyCount > 1) throw invalid("每个来源只能定义一个明细键字段");
        if (hasImportDetails && detailKeyCount != 1) throw invalid("含明细列的来源必须定义一个明细键字段");
        if (detailKeyCount == 1) {
            FieldInput key = fields.stream().filter(FieldInput::detailKey).findFirst().orElseThrow();
            if (!"detail".equals(key.section()) || !key.importColumn() || !key.required())
                throw invalid("明细键字段必须是必填的明细导入列");
        }

        CrmCatalog.Source existing = catalog.sourceAny(sourceKey);
        int displayOrder = existing == null ? nextDisplayOrder() : existing.displayOrder();
        if (input.get("displayOrder") instanceof Number number) displayOrder = number.intValue();
        if (existing == null)
            db.update("INSERT INTO customer_sources(source_key,name,default_customer_kind,display_order,active) "
                    + "VALUES(?,?,?,?,?)", sourceKey, name, kind, displayOrder, active ? 1 : 0);
        else
            db.update("UPDATE customer_sources SET name=?,default_customer_kind=?,active=?,row_version=row_version+1,"
                            + "updated_at=UTC_TIMESTAMP(6) WHERE source_key=?",
                    name, kind, active ? 1 : 0, sourceKey);
        db.update("INSERT INTO organization_customer_sources(organization_id,source_key,display_name) "
                        + "VALUES(?,?,?) ON DUPLICATE KEY UPDATE display_name=VALUES(display_name)",
                actor.organizationId(), sourceKey, name);

        List<String> keep = new ArrayList<>();
        for (FieldInput field : fields) {
            keep.add(field.key());
            upsert(sourceKey, field);
        }
        List<Object> args = new ArrayList<>();
        args.add(sourceKey);
        args.addAll(keep);
        db.update("UPDATE customer_source_fields SET active=0,row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) "
                + "WHERE source_key=? AND field_key NOT IN (" + placeholders(keep.size()) + ")", args.toArray());
        Map<String,Object> audit = new LinkedHashMap<>();
        audit.put("sourceKey", sourceKey);
        audit.put("name", name);
        audit.put("active", active);
        audit.put("fields", fields.size());
        audit.put("importColumns", fields.stream().filter(FieldInput::importColumn).count());
        db.update("INSERT INTO audit_logs(id,organization_id,actor_id,object_id,action,details_json) "
                        + "VALUES(?,?,?,?,?,?)", Db.id(), actor.organizationId(), actor.id(), null,
                "crm.source_template.saved", db.json(audit));
        return template(actor, sourceKey);
    }

    public TemplateFile workbook(Actor actor, String sourceKey) {
        permissions.requireFounder(actor);
        CrmCatalog.Source source = catalog.sourceAny(sourceKey);
        if (source == null) throw notFound();
        List<CrmCatalog.Field> fields = catalog.fieldsAny(sourceKey).stream()
                .filter(CrmCatalog.Field::active).filter(CrmCatalog.Field::importColumn).toList();
        if (fields.isEmpty()) throw invalid("该来源还没有可导入的字段");
        return new TemplateFile(reader.template(fields, source.name()), source.name() + "导入模板.xlsx");
    }

    private void upsert(String sourceKey, FieldInput field) {
        db.update("INSERT INTO customer_source_fields(source_key,field_key,header_name,display_label,value_type,section,"
                        + "display_order,read_only,matching_key,detail_key,required,import_column,active) "
                        + "VALUES(?,?,?,?,?,?,?,?,?,?,?,?,1) ON DUPLICATE KEY UPDATE "
                        + "header_name=VALUES(header_name),display_label=VALUES(display_label),"
                        + "value_type=VALUES(value_type),section=VALUES(section),"
                        + "display_order=VALUES(display_order),read_only=VALUES(read_only),"
                        + "matching_key=VALUES(matching_key),detail_key=VALUES(detail_key),"
                        + "required=VALUES(required),import_column=VALUES(import_column),active=1,"
                        + "row_version=row_version+1,updated_at=UTC_TIMESTAMP(6)",
                sourceKey, field.key(), field.header(), field.header(), field.type(), field.section(), field.order(),
                field.readOnly() ? 1 : 0, field.matchingKey() ? 1 : 0, field.detailKey() ? 1 : 0,
                field.required() ? 1 : 0, field.importColumn() ? 1 : 0);
    }

    private FieldInput field(Map<String,Object> input, int index) {
        allowed(input, Set.of("key", "header", "label", "type", "section", "order", "readOnly",
                "matchingKey", "detailKey", "required", "importColumn"));
        String key = required(input.get("key"), "字段标识", 64);
        if (!FIELD_KEY.matcher(key).matches())
            throw invalid("字段标识只能使用小写字母、数字和下划线，且以字母开头");
        String header = required(input.containsKey("header") ? input.get("header") : input.get("label"), "表头", 120);
        String type = required(input.get("type"), "字段类型", 12);
        if (!TYPES.contains(type)) throw invalid("字段类型无效：" + header);
        String section = required(input.get("section"), "字段位置", 12);
        if (!SECTIONS.contains(section)) throw invalid("字段位置无效：" + header);
        int order = input.get("order") instanceof Number number ? number.intValue() : (index + 1) * 10;
        if (order < 0 || order > 100000) throw invalid("字段顺序无效：" + header);
        boolean importColumn = bool(input.get("importColumn"), true);
        boolean required = bool(input.get("required"), false);
        if (required && !importColumn) throw invalid("必填字段必须同时是导入列：" + header);
        return new FieldInput(key, header, type, section, order, bool(input.get("readOnly"), false),
                bool(input.get("matchingKey"), false), bool(input.get("detailKey"), false), required, importColumn);
    }

    private int nextDisplayOrder() {
        var row = db.find("SELECT COALESCE(MAX(display_order),0)+10 AS next FROM customer_sources");
        return (int) n(row, "next");
    }

    private record FieldInput(String key, String header, String type, String section, int order,
                              boolean readOnly, boolean matchingKey, boolean detailKey,
                              boolean required, boolean importColumn) {}

    private static boolean bool(Object value, boolean fallback) {
        if (value == null) return fallback;
        if (value instanceof Boolean flag) return flag;
        if (value instanceof Number number) return number.intValue() != 0;
        String text = value.toString().strip().toLowerCase();
        if (text.isEmpty()) return fallback;
        return "true".equals(text) || "1".equals(text);
    }

    private static String required(Object value, String label, int max) {
        String text = value == null ? null : value.toString().strip();
        if (text == null || text.isEmpty()) throw invalid("请填写" + label);
        if (text.length() > max) throw invalid(label + "最多" + max + "字");
        return text;
    }

    private static String optional(Object value, int max) {
        if (value == null) return null;
        String text = value.toString().strip();
        if (text.isEmpty()) return null;
        if (text.length() > max) throw invalid("字段长度超出限制");
        return text;
    }

    private static void allowed(Map<String,Object> input, Set<String> keys) {
        if (!keys.containsAll(input.keySet())) throw invalid("请求含不支持的字段");
    }

    private static String placeholders(int count) {
        return String.join(",", java.util.Collections.nCopies(count, "?"));
    }

    private static ApiException notFound() {
        return new ApiException(404, "SOURCE_NOT_FOUND", "信息源不存在");
    }

    private static ApiException invalid(String message) {
        return new ApiException(400, "INVALID_INPUT", message);
    }
}
