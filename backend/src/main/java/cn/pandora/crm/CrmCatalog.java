package cn.pandora.crm;

import cn.pandora.common.Db;
import org.springframework.stereotype.Component;

import java.util.List;
import java.util.Map;

import static cn.pandora.common.Db.s;

/**
 * Stable source and field definitions. Source keys, field keys and detail keys are the durable
 * identities used by grants, imported rows and source cards; headers and display names may change.
 */
@Component
public class CrmCatalog {
    public record Source(String key, String name, String defaultCustomerKind, boolean active, long rowVersion,
                         int displayOrder) {}

    public record Field(String key, String header, String label, String type, String section, boolean readOnly,
                        boolean matchingKey, boolean detailKey, boolean required, boolean importColumn,
                        boolean active, int displayOrder) {
        public Field(String key, String header, String type, String section, boolean readOnly,
                     boolean matchingKey, boolean detailKey, boolean required, boolean importColumn,
                     boolean active, int displayOrder) {
            this(key, header, header, type, section, readOnly, matchingKey, detailKey, required,
                    importColumn, active, displayOrder);
        }
    }

    private static final String SOURCE_COLUMNS =
            "source_key,name,default_customer_kind,display_order,active,row_version";

    private final Db db;

    public CrmCatalog(Db db) {
        this.db = db;
    }

    public List<Source> sources() {
        return db.list("SELECT " + SOURCE_COLUMNS + " FROM customer_sources "
                        + "WHERE active=1 ORDER BY display_order,source_key")
                .stream().map(this::sourceRow).toList();
    }

    /** Founder template maintenance sees retired sources as well. */
    public List<Source> allSources() {
        return db.list("SELECT " + SOURCE_COLUMNS + " FROM customer_sources "
                        + "ORDER BY display_order,source_key")
                .stream().map(this::sourceRow).toList();
    }

    public Source source(String sourceKey) {
        if (sourceKey == null || sourceKey.isBlank()) return null;
        var row = db.find("SELECT " + SOURCE_COLUMNS + " FROM customer_sources "
                + "WHERE source_key=? AND active=1", sourceKey);
        return row == null ? null : sourceRow(row);
    }

    /** Template maintenance resolves retired sources so a founder can reactivate or edit them. */
    public Source sourceAny(String sourceKey) {
        if (sourceKey == null || sourceKey.isBlank()) return null;
        var row = db.find("SELECT " + SOURCE_COLUMNS + " FROM customer_sources WHERE source_key=?", sourceKey);
        return row == null ? null : sourceRow(row);
    }

    public List<Field> fields(String sourceKey) {
        return fieldRows(sourceKey, true);
    }

    public List<Field> fieldsAny(String sourceKey) {
        return fieldRows(sourceKey, false);
    }

    private List<Field> fieldRows(String sourceKey, boolean activeOnly) {
        return db.list("SELECT field_key,header_name,value_type,section,read_only,matching_key,detail_key,"
                                + "display_label,required,import_column,active,display_order FROM customer_source_fields "
                                + "WHERE source_key=?" + (activeOnly ? " AND active=1" : "")
                                + " ORDER BY section DESC,display_order,field_key", sourceKey)
                .stream().map(CrmCatalog::fieldRow).toList();
    }

    public Field field(String sourceKey, String fieldKey) {
        if (fieldKey == null || fieldKey.isBlank()) return null;
        var row = db.find("SELECT field_key,header_name,value_type,section,read_only,matching_key,detail_key,"
                        + "display_label,required,import_column,active,display_order FROM customer_source_fields "
                        + "WHERE source_key=? AND field_key=? AND active=1",
                sourceKey, fieldKey);
        return row == null ? null : fieldRow(row);
    }

    public Map<String,Object> serialize(Source source, List<Field> fields) {
        Map<String,Object> item = new java.util.LinkedHashMap<>();
        item.put("key", source.key());
        item.put("name", source.name());
        item.put("defaultCustomerKind", source.defaultCustomerKind() == null ? "" : source.defaultCustomerKind());
        item.put("active", source.active());
        item.put("rowVersion", source.rowVersion());
        item.put("fields", fields.stream().map(field -> {
            java.util.Map<String,Object> node = new java.util.LinkedHashMap<>();
            node.put("key", field.key());
            node.put("label", field.label());
            node.put("header", field.header());
            node.put("type", field.type());
            node.put("section", field.section());
            node.put("readOnly", field.readOnly());
            node.put("matchingKey", field.matchingKey());
            node.put("detailKey", field.detailKey());
            node.put("required", field.required());
            node.put("importColumn", field.importColumn());
            node.put("active", field.active());
            node.put("order", field.displayOrder());
            return node;
        }).toList());
        return item;
    }

    private Source sourceRow(Map<String,Object> row) {
        return new Source(s(row, "sourceKey"), s(row, "name"), s(row, "defaultCustomerKind"),
                flag(row.get("active")), Db.n(row, "rowVersion"), (int) Db.n(row, "displayOrder"));
    }

    private static Field fieldRow(Map<String,Object> row) {
        return new Field(s(row, "fieldKey"), s(row, "headerName"), s(row, "displayLabel"), s(row, "valueType"),
                s(row, "section"), flag(row.get("readOnly")), flag(row.get("matchingKey")),
                flag(row.get("detailKey")), flag(row.get("required")), flag(row.get("importColumn")),
                flag(row.get("active")), (int) Db.n(row, "displayOrder"));
    }

    private static boolean flag(Object value) {
        return Boolean.TRUE.equals(value) || value instanceof Number number && number.intValue() == 1;
    }
}
