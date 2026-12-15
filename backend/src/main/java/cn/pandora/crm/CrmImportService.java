package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import cn.pandora.common.Writes;
import org.springframework.stereotype.Service;

import java.math.BigDecimal;
import java.math.BigInteger;
import java.math.RoundingMode;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

import static cn.pandora.common.Db.n;
import static cn.pandora.common.Db.s;

/**
 * Excel import for one information source. A preview is a durable batch that never writes customer
 * data. Confirmation re-validates the operator's authority, the source version, the resolved
 * customer matches and every affected card/detail row version inside one transaction before any
 * write. Blank cells preserve existing values; an import never touches another source or the
 * customer profile.
 */
@Service
public class CrmImportService {
    public static final Duration PREVIEW_TTL = Duration.ofHours(24);
    private static final int MAX_RESOLUTIONS = 5000;
    private static final String GENERATED_RECORD_FIELD = "batch_row_identity";
    private static final int GENERATED_RECORD_VERSION = 2;

    private final Db db;
    private final CrmPermissions permissions;
    private final CrmCatalog catalog;
    private final CrmExcelReader reader;
    private final Clock clock;

    public CrmImportService(Db db, CrmPermissions permissions, CrmCatalog catalog, CrmExcelReader reader,
                            Clock clock) {
        this.db = db;
        this.permissions = permissions;
        this.catalog = catalog;
        this.reader = reader;
        this.clock = clock;
    }

    // ---- Workbook inspection and preview.

    public Map<String,Object> inspect(Actor actor, String fileName, byte[] content) {
        permissions.requireImportOperator(actor);
        List<CrmExcelReader.SheetInfo> sheets;
        try {
            sheets = reader.sheets(content);
        } catch (CrmExcelReader.ExcelException error) {
            throw new ApiException(400, error.code, error.getMessage());
        }
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("fileName", cleanFileName(fileName));
        result.put("byteSize", content == null ? 0 : content.length);
        result.put("sha256", sha256(content));
        result.put("sheets", sheets.stream().map(sheet -> {
            Map<String,Object> item = new LinkedHashMap<>();
            item.put("name", sheet.name());
            item.put("index", sheet.index());
            item.put("headers", reader.read(content, sheet.name()).headers());
            return item;
        }).toList());
        return result;
    }

    public Map<String,Object> sources(Actor actor) {
        permissions.requireImportOperator(actor);
        return Map.of("items", db.list("SELECT os.source_key,os.display_name AS name FROM organization_customer_sources os "
                + "JOIN customer_sources s ON s.source_key=os.source_key WHERE os.organization_id=? AND s.active=1 "
                + "ORDER BY os.display_name,os.source_key", actor.organizationId()));
    }

    private CrmCatalog.Source selectSource(Actor actor, String sourceKey, String sourceName) {
        if (sourceKey != null && !sourceKey.isBlank()) {
            var owned = db.find("SELECT source_key FROM organization_customer_sources WHERE organization_id=? AND source_key=?",
                    actor.organizationId(), sourceKey);
            if (owned == null) throw new ApiException(404, "SOURCE_NOT_FOUND", "来源不存在或无权使用");
            return requireSource(sourceKey);
        }
        String name = sourceName == null ? "" : sourceName.strip();
        if (name.isEmpty() || name.length() > 80)
            throw new ApiException(400, "INVALID_INPUT", "请选择来源或填写不超过 80 字的来源名称");
        var matches = db.list("SELECT source_key FROM organization_customer_sources "
                + "WHERE organization_id=? AND display_name=? ORDER BY source_key LIMIT 2",
                actor.organizationId(), name);
        if (matches.size() > 1)
            throw new ApiException(409, "SOURCE_NAME_AMBIGUOUS", "同名来源不止一项，请从已有来源中选择");
        if (!matches.isEmpty()) return requireSource(s(matches.getFirst(), "sourceKey"));
        String key = "pc_" + Db.id().replace("-", "");
        db.update("INSERT INTO customer_sources(source_key,name,display_order) VALUES(?,?,90)", key, name);
        db.update("INSERT INTO organization_customer_sources(organization_id,source_key,display_name) VALUES(?,?,?)",
                actor.organizationId(), key, name);
        return requireSource(key);
    }

    private record Mapping(List<CrmCatalog.Field> fields, HeaderCheck headers, Map<String,Object> stored) {}

    private Mapping prepareMapping(CrmCatalog.Source source, List<String> headers, String nameColumn,
                                   String recordColumn, Map<String,String> labels, String hash) {
        if (headers == null || headers.isEmpty() || nameColumn == null || !headers.contains(nameColumn))
            throw new ApiException(400, "INVALID_INPUT", "请选择表头中的客户名称列");
        if (recordColumn != null && !recordColumn.isBlank()
                && (!headers.contains(recordColumn) || recordColumn.equals(nameColumn)))
            throw new ApiException(400, "INVALID_INPUT", "记录标识列无效");
        if (headers.stream().anyMatch(h -> h == null || h.isBlank()) || new LinkedHashSet<>(headers).size() != headers.size())
            throw new ApiException(400, "INVALID_INPUT", "工作表表头不能留空或重复");
        List<CrmCatalog.Field> known = catalog.fieldsAny(source.key());
        List<CrmCatalog.Field> selected = new ArrayList<>();
        Map<String,Integer> positions = new LinkedHashMap<>();
        for (int index = 0; index < headers.size(); index++) {
            String header = headers.get(index);
            if (header.length() > 120) throw new ApiException(400, "INVALID_INPUT", "表头最多 120 字");
            boolean name = header.equals(nameColumn);
            boolean detail = header.equals(recordColumn);
            CrmCatalog.Field old = name
                    ? known.stream().filter(CrmCatalog.Field::matchingKey).findFirst().orElse(null)
                    : known.stream().filter(f -> !f.matchingKey() && f.header().equals(header)).findFirst().orElse(null);
            String key = name ? "user_name" : old != null ? old.key()
                    : "col_" + sha256(header.getBytes(StandardCharsets.UTF_8)).substring(0, 20);
            String label = name ? "客户名称" : labels == null ? null : labels.get(header);
            if (label == null || label.isBlank()) label = old != null ? old.label() : header;
            label = label.strip();
            if (label.length() > 120 || !label.matches(".*\\p{IsHan}.*"))
                throw new ApiException(400, "INVALID_INPUT", "请为「" + header + "」填写中文展示标签");
            if (old == null) {
                db.update("INSERT INTO customer_source_fields(source_key,field_key,header_name,display_label,value_type,section,"
                                + "display_order,read_only,matching_key,detail_key,required,import_column,active) "
                                + "VALUES(?,?,?,?,?,?,?,?,?,?,?,?,1)", source.key(), key, header, label,
                        "text", name ? "summary" : "detail", index, name ? 1 : 0, name ? 1 : 0,
                        detail ? 1 : 0, name ? 1 : 0, 1);
            } else if (!label.equals(old.label()) || !old.active()) {
                db.update("UPDATE customer_source_fields SET display_label=?,active=1 WHERE source_key=? AND field_key=?",
                        label, source.key(), key);
            }
            CrmCatalog.Field field = new CrmCatalog.Field(key, header, label,
                    old == null ? "text" : old.type(), name ? "summary" : old == null ? "detail" : old.section(),
                    name, name, detail,
                    name || detail, true, true, index);
            selected.add(field);
            positions.put(key, index);
        }
        if (recordColumn == null || recordColumn.isBlank()) {
            selected.add(new CrmCatalog.Field(GENERATED_RECORD_FIELD, "", "记录标识", "text", "detail",
                    false, false, true, true, true, true, headers.size()));
        }
        CrmCatalog.Field matching = selected.stream().filter(CrmCatalog.Field::matchingKey).findFirst().orElseThrow();
        HeaderCheck checked = new HeaderCheck(positions, Map.of(), matching, List.of(), List.of());
        Map<String,Object> stored = new LinkedHashMap<>();
        stored.put("fields", selected);
        stored.put("indexByField", positions);
        stored.put("nameColumn", nameColumn);
        stored.put("recordColumn", recordColumn == null ? "" : recordColumn);
        if (recordColumn == null || recordColumn.isBlank()) {
            stored.put("generatedRecordVersion", GENERATED_RECORD_VERSION);
        }
        stored.put("fileHash", hash);
        return new Mapping(selected, checked, stored);
    }

    private Mapping loadMapping(Map<String,Object> batch) {
        if (batch.get("mappingJson") == null)
            throw new ApiException(409, "IMPORT_LEGACY_PREVIEW", "旧版预览请重新上传文件");
        Map<String,Object> stored = db.parse(s(batch, "mappingJson"));
        if ("".equals(str(stored.get("recordColumn"))) &&
                intOf(stored.get("generatedRecordVersion")) != GENERATED_RECORD_VERSION)
            throw new ApiException(409, "IMPORT_LEGACY_PREVIEW", "旧版预览请重新上传文件");
        List<CrmCatalog.Field> fields = new ArrayList<>();
        for (var row : maps(stored.get("fields"))) {
            fields.add(new CrmCatalog.Field(str(row.get("key")), str(row.get("header")), str(row.get("label")),
                    str(row.get("type")), str(row.get("section")), boolOf(row.get("readOnly")),
                    boolOf(row.get("matchingKey")), boolOf(row.get("detailKey")), boolOf(row.get("required")),
                    boolOf(row.get("importColumn")), boolOf(row.get("active")), intOf(row.get("displayOrder"))));
        }
        Map<String,Integer> positions = new LinkedHashMap<>();
        for (var entry : map(stored.get("indexByField")).entrySet()) positions.put(entry.getKey(), intOf(entry.getValue()));
        CrmCatalog.Field matching = fields.stream().filter(CrmCatalog.Field::matchingKey).findFirst().orElseThrow();
        return new Mapping(fields, new HeaderCheck(positions, Map.of(), matching, List.of(), List.of()), stored);
    }

    public Map<String,Object> preview(Actor actor, String sourceKey, String sourceName, String sheetName,
                                      String nameColumn, String recordColumn, Map<String,String> labels,
                                      String fileName, byte[] content) {
        permissions.requireImportOperator(actor);
        CrmExcelReader.SheetValue sheet;
        try {
            sheet = reader.read(content, sheetName);
        } catch (CrmExcelReader.ExcelException error) {
            throw new ApiException(400, error.code, error.getMessage());
        }
        CrmCatalog.Source source = selectSource(actor, sourceKey, sourceName);
        String hash = sha256(content);
        Mapping mapping = prepareMapping(source, sheet.headers(), nameColumn, recordColumn, labels, hash);
        List<CrmCatalog.Field> fields = mapping.fields();
        String fileNameClean = cleanFileName(fileName);
        HeaderCheck headers = mapping.headers();
        String batchId = Db.id();
        Map<String,Object> batch = new LinkedHashMap<>();
        batch.put("id", batchId);
        batch.put("source", source);
        batch.put("fields", fields);
        batch.put("fileName", fileNameClean);
        batch.put("hash", hash);
        batch.put("sheet", sheet.name());
        batch.put("mapping", mapping.stored());
        batch.put("status", headers.fatal().isEmpty() && !sheet.rows().isEmpty() ? "preview" : "failed");
        batch.put("error", headers.fatal().isEmpty() && !sheet.rows().isEmpty() ? null
                : fatalError(headers.fatal(), sheet.rows().isEmpty() ? emptyWorkbookIssue(sheet.name()) : null));
        insertBatch(actor, batch);

        if ("failed".equals(batch.get("status"))) {
            updateBatchFailure(actor.organizationId(), batchId, map(batch.get("error")));
            return batchView(actor, batchId);
        }

        boolean generated = mapping.stored().containsKey("generatedRecordVersion");
        Map<Integer,String> legacyKeys = generated
                ? legacyRecordKeys(actor.organizationId(), source.key(), hash, sheet.name(), nameColumn) : Map.of();
        String fallbackPrefix = generated ? "row_" +
                sha256(db.json(List.of(hash, sheet.name(), nameColumn)).getBytes(StandardCharsets.UTF_8)) + "_" : null;
        List<Map<String,Object>> drafts = new ArrayList<>();
        for (var row : sheet.rows()) {
            String fallbackKey = generated
                    ? legacyKeys.getOrDefault(row.rowNo(), fallbackPrefix + row.rowNo()) : null;
            Map<String,Object> draft = draft(fields, headers, row, fallbackKey);
            drafts.add(draft);
            insertRow(actor, batchId, draft);
        }
        PlanResult plan = computePlan(actor.organizationId(), source, fields, drafts, headers.indexByField());
        updateBatchPlan(actor.organizationId(), batchId, plan);
        updateRowStates(actor, batchId, plan.rowStates());
        return batchView(actor, batchId);
    }

    @SuppressWarnings("unchecked")
    public Map<String,Object> resolve(Actor actor, String batchId, String match, Map<String,Object> input) {
        permissions.requireImportOperator(actor);
        Map<String,Object> batch = loadBatch(actor, batchId);
        requirePreviewStatus(batch);
        Writes.checkVersion(match, n(batch, "rowVersion"));
        requireFresh(batch);
        allowed(input, Set.of("resolutions"));
        if (!(input.get("resolutions") instanceof List<?> rawResolutions))
            throw new ApiException(400, "INVALID_INPUT", "请提供需要处理的预览行");
        if (rawResolutions.size() > MAX_RESOLUTIONS) throw new ApiException(400, "INVALID_INPUT", "处理行数量过多");
        CrmCatalog.Source source = requireSource(s(batch, "sourceKey"));
        Mapping mapping = loadMapping(batch);
        List<CrmCatalog.Field> fields = mapping.fields();
        Map<String,Integer> cellIndex = mapping.headers().indexByField();
        Map<Integer,Map<String,Object>> rowOverrides = new LinkedHashMap<>();
        for (Object raw : rawResolutions) {
            if (!(raw instanceof Map<?,?>)) throw new ApiException(400, "INVALID_INPUT", "处理行格式不正确");
            Map<String,Object> resolution = map(raw);
            allowed(resolution, Set.of("rowNo", "customerId", "newCustomerKind", "fields"));
            Integer rowNo = intOrNull(resolution.get("rowNo"));
            if (rowNo == null || rowNo < 2) throw new ApiException(400, "INVALID_INPUT", "行号无效");
            var row = db.find("SELECT * FROM crm_import_rows WHERE organization_id=? AND batch_id=? AND row_no=?",
                    actor.organizationId(), batchId, rowNo);
            if (row == null) throw new ApiException(404, "IMPORT_ROW_NOT_FOUND", "预览中不存在该行");
            String customerId = resolution.containsKey("customerId") ? str(resolution.get("customerId")) : null;
            if (customerId != null) {
                var stored = maps(db.parse(s(batch, "planJson")).get("customers")).stream()
                        .filter(group -> group.get("rows") instanceof List<?> rows
                                && rows.stream().anyMatch(number -> intOf(number) == rowNo))
                        .findFirst().orElse(null);
                var previewMatch = stored == null ? Map.<String,Object>of() : map(stored.get("customerMatch"));
                String name = stored == null ? null : str(stored.get("userName"));
                if (name == null ||
                        !previewMatch.equals(customerMatch(actor.organizationId(), source.key(), name,
                                customersByName(actor.organizationId(), name))) ||
                        (!map(previewMatch.get("candidates")).containsKey(customerId) &&
                                !offeredOwner(actor.organizationId(), source.key(), stored, row, customerId)))
                    throw stale("所选客户不在当前预览候选范围，请重新预览");
            }
            String kind = str(resolution.get("newCustomerKind"));
            if (kind != null && !Set.of("personal", "company").contains(kind))
                throw new ApiException(400, "INVALID_INPUT", "客户类型无效");
            Map<String,Object> overrides = new LinkedHashMap<>();
            if (resolution.containsKey("customerId")) overrides.put("customerId", customerId);
            if (resolution.containsKey("newCustomerKind")) overrides.put("newCustomerKind", kind);
            if (resolution.get("fields") instanceof Map<?,?> rawFields) {
                Map<String,Object> fieldOverrides = new LinkedHashMap<>();
                for (var entry : rawFields.entrySet()) {
                    String key = String.valueOf(entry.getKey());
                    CrmCatalog.Field field = field(fields, key);
                    if (field == null) throw new ApiException(400, "INVALID_INPUT", "字段不存在：" + key);
                    if (field.matchingKey())
                        throw new ApiException(400, "INVALID_INPUT", "客户名称不能通过行处理修改");
                    if (GENERATED_RECORD_FIELD.equals(key))
                        throw new ApiException(400, "INVALID_INPUT", "系统生成的记录标识不能修改");
                    if (entry.getValue() == null) fieldOverrides.put(key, null);
                    else if (entry.getValue() instanceof Map<?,?> || entry.getValue() instanceof List<?>)
                        throw new ApiException(400, "INVALID_INPUT", "字段值格式不正确：" + field.header());
                    else fieldOverrides.put(key, String.valueOf(entry.getValue()));
                }
                overrides.put("fields", fieldOverrides);
            }
            rowOverrides.put(rowNo, overrides);
        }

        for (var entry : rowOverrides.entrySet()) {
            var row = db.one("SELECT * FROM crm_import_rows WHERE organization_id=? AND batch_id=? AND row_no=?",
                    actor.organizationId(), batchId, entry.getKey());
            Map<String,Object> resolved = row.get("resolvedJson") == null ? new LinkedHashMap<>()
                    : new LinkedHashMap<>(db.parse(s(row, "resolvedJson")));
            Map<String,Object> incoming = entry.getValue();
            if (incoming.containsKey("customerId")) {
                Object value = incoming.get("customerId");
                if (value == null) resolved.remove("customerId"); else resolved.put("customerId", value);
            }
            if (incoming.containsKey("newCustomerKind")) {
                Object value = incoming.get("newCustomerKind");
                if (value == null) resolved.remove("newCustomerKind"); else resolved.put("newCustomerKind", value);
            }
            if (incoming.get("fields") instanceof Map<?,?> incomingFields) {
                Map<String,Object> merged = new LinkedHashMap<>(
                        resolved.get("fields") instanceof Map<?,?> existing ? map(existing) : Map.of());
                for (var field : incomingFields.entrySet()) {
                    if (field.getValue() == null) merged.remove(field.getKey());
                    else merged.put(String.valueOf(field.getKey()), field.getValue());
                }
                if (merged.isEmpty()) resolved.remove("fields"); else resolved.put("fields", merged);
            }
            db.update("UPDATE crm_import_rows SET resolved_json=? WHERE organization_id=? AND batch_id=? AND row_no=?",
                    db.json(resolved), actor.organizationId(), batchId, entry.getKey());
        }

        List<Map<String,Object>> drafts = new ArrayList<>();
        for (var row : db.list("SELECT * FROM crm_import_rows WHERE organization_id=? AND batch_id=? ORDER BY row_no",
                actor.organizationId(), batchId)) {
            drafts.add(rebuildDraft(fields, cellIndex, row));
        }
        PlanResult plan = computePlan(actor.organizationId(), source, fields, drafts, cellIndex);
        updateBatchPlan(actor.organizationId(), batchId, plan);
        updateRowStates(actor, batchId, plan.rowStates());
        return batchView(actor, batchId);
    }

    // ---- Batch reads.

    public Map<String,Object> batches(Actor actor, Map<String,String> filters) {
        permissions.requireImportOperator(actor);
        int limit = limit(filters.get("limit")), offset = offset(filters.get("offset"));
        String ownerFilter = actor.administrator() ? " AND created_by=?" : "";
        Object[] totalArgs = actor.administrator() ? new Object[]{actor.organizationId(), actor.id()}
                : new Object[]{actor.organizationId()};
        long total = n(db.one("SELECT COUNT(*) AS total FROM crm_import_batches WHERE organization_id=?" + ownerFilter,
                totalArgs), "total");
        List<Map<String,Object>> items = new ArrayList<>();
        for (var row : db.list("SELECT b.*,s.name AS source_name,COALESCE(u.display_name,au.display_name) AS creator_name,"
                        + "COALESCE(cu.display_name,acu.display_name) AS confirmer_name FROM crm_import_batches b "
                        + "JOIN customer_sources s ON s.source_key=b.source_key "
                        + "LEFT JOIN users u ON u.organization_id=b.organization_id AND u.id=b.created_by "
                        + "LEFT JOIN admin_accounts au ON au.organization_id=b.organization_id AND au.id=b.created_by "
                        + "LEFT JOIN users cu ON cu.organization_id=b.organization_id AND cu.id=b.confirmed_by "
                        + "LEFT JOIN admin_accounts acu ON acu.organization_id=b.organization_id AND acu.id=b.confirmed_by "
                        + "WHERE b.organization_id=?" + (actor.administrator() ? " AND b.created_by=?" : "")
                        + " ORDER BY b.created_at DESC,b.id DESC LIMIT ? OFFSET ?",
                actor.administrator() ? new Object[]{actor.organizationId(), actor.id(), limit, offset}
                        : new Object[]{actor.organizationId(), limit, offset})) {
            Map<String,Object> item = new LinkedHashMap<>();
            item.put("id", s(row, "id"));
            item.put("sourceKey", s(row, "sourceKey"));
            item.put("sourceName", s(row, "sourceName"));
            item.put("status", s(row, "status"));
            item.put("fileName", s(row, "fileName"));
            item.put("sheet", s(row, "sheetName"));
            item.put("templateVersion", n(row, "templateVersion"));
            item.put("createdBy", s(row, "createdBy"));
            item.put("creatorName", s(row, "creatorName"));
            item.put("createdAt", s(row, "createdAt"));
            item.put("confirmedAt", s(row, "confirmedAt"));
            item.put("confirmerName", s(row, "confirmerName"));
            item.put("rowVersion", n(row, "rowVersion"));
            item.put("expiresAt", expiresAt(row).toString());
            Map<String,Object> preview = row.get("previewJson") == null ? Map.of() : db.parse(s(row, "previewJson"));
            Map<String,Object> result = row.get("resultJson") == null ? Map.of() : db.parse(s(row, "resultJson"));
            item.put("totals", preview.getOrDefault("totals", result.getOrDefault("totals", Map.of())));
            item.put("confirmable", "preview".equals(s(row, "status"))
                    && preview.get("error") == null && Boolean.TRUE.equals(preview.get("confirmable")));
            items.add(item);
        }
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("items", items);
        result.put("total", total);
        result.put("limit", limit);
        result.put("offset", offset);
        result.put("nextOffset", offset + items.size() < total ? offset + items.size() : null);
        return result;
    }

    public Map<String,Object> batch(Actor actor, String batchId) {
        permissions.requireImportOperator(actor);
        return batchView(actor, batchId);
    }

    // ---- Confirmation.

    public Map<String,Object> confirm(Actor actor, String batchId, String match) {
        permissions.requireImportOperator(actor);
        Map<String,Object> batch = loadBatch(actor, batchId);
        requirePreviewStatus(batch);
        loadMapping(batch);
        Writes.checkVersion(match, n(batch, "rowVersion"));
        requireFresh(batch);
        Map<String,Object> error = batch.get("errorJson") == null ? null : db.parse(s(batch, "errorJson"));
        if (error != null) throw new ApiException(409, "IMPORT_BATCH_FAILED", "该批次存在无法导入的问题，请修正后重新预览");
        Map<String,Object> plan = batch.get("planJson") == null ? Map.of() : db.parse(s(batch, "planJson"));
        if (intOf(plan.get("blocking")) > 0)
            throw new ApiException(409, "IMPORT_HAS_CONFLICTS", "该批次仍有待处理的冲突或错误，尚未写入任何数据");
        CrmCatalog.Source source = catalog.sourceAny(s(batch, "sourceKey"));
        if (source == null || !source.active() || source.rowVersion() != n(batch, "templateVersion"))
            throw new ApiException(409, "IMPORT_TEMPLATE_CHANGED", "来源模板已更新，请重新预览并确认");
        revalidate(actor, source, plan);
        apply(actor, batch, plan);
        return batchView(actor, batchId);
    }

    private void revalidate(Actor actor, CrmCatalog.Source source, Map<String,Object> plan) {
        String organizationId = actor.organizationId();
        for (Map<String,Object> customer : maps(plan.get("customers"))) {
            String action = str(customer.get("action"));
            if ("conflict".equals(action)) throw stale("预览存在冲突，请重新预览");
            boolean newCustomer = boolOf(customer.get("newCustomer"));
            String userName = str(customer.get("userName"));
            String customerId = str(customer.get("customerId"));
            var match = customerMatch(organizationId, source.key(), userName,
                    customersByName(organizationId, userName));
            if (!match.equals(map(customer.get("customerMatch"))))
                throw stale("客户「" + userName + "」的匹配对象已变化，请重新预览");
            Map<String,Object> card = map(customer.get("card"));
            boolean cardExists = boolOf(card.get("exists"));
            if (cardExists) {
                var row = db.find("SELECT * FROM customer_source_cards WHERE organization_id=? AND id=?",
                        organizationId, str(card.get("id")));
                if (row == null || !Objects.equals(s(row, "customerId"), customerId)
                        || n(row, "rowVersion") != longOf(card.get("rowVersion")))
                    throw stale("客户「" + userName + "」的来源卡在预览后已变化，请重新预览");
            } else if (!newCustomer) {
                if (db.find("SELECT id FROM customer_source_cards WHERE organization_id=? AND customer_id=? "
                                + "AND source_key=?", organizationId, customerId, source.key()) != null)
                    throw stale("客户「" + userName + "」的来源卡在预览后已创建，请重新预览");
            }
            for (Map<String,Object> detail : maps(customer.get("details"))) {
                String detailKey = str(detail.get("detailKey"));
                var owners = recordOwners(organizationId, source.key(), detailKey);
                if (!owners.equals(maps(detail.get("owners")))
                        || owners.stream().anyMatch(owner -> !Objects.equals(s(owner, "customerId"), customerId)))
                    throw stale("订单或明细「" + detailKey + "」的归属已变化，请重新预览");
                String id = str(detail.get("id"));
                if (id != null) {
                    var row = db.find("SELECT d.*,c.customer_id,c.source_key FROM customer_source_details d "
                                    + "JOIN customer_source_cards c ON c.organization_id=d.organization_id AND c.id=d.card_id "
                                    + "WHERE d.organization_id=? AND d.id=?",
                            organizationId, id);
                    if (row == null || !Objects.equals(s(row, "customerId"), customerId)
                            || !source.key().equals(s(row, "sourceKey"))
                            || !detailKey.equals(s(row, "detailKey"))
                            || n(row, "rowVersion") != longOf(detail.get("rowVersion")))
                        throw stale("订单或明细「" + detailKey + "」在预览后已变化，请重新预览");
                    boolean deleted = row.get("deletedAt") != null;
                    if (deleted != boolOf(detail.get("deleted")))
                        throw stale("订单或明细「" + detailKey + "」在预览后已变化，请重新预览");
                } else if (cardExists) {
                    if (db.find("SELECT id FROM customer_source_details WHERE organization_id=? AND card_id=? "
                                    + "AND detail_key=?", organizationId, str(card.get("id")), detailKey) != null)
                        throw stale("订单或明细「" + detailKey + "」在预览后已存在，请重新预览");
                }
            }
        }
    }

    private Map<String,Object> apply(Actor actor, Map<String,Object> batch, Map<String,Object> plan) {
        String organizationId = actor.organizationId();
        String sourceKey = s(batch, "sourceKey");
        String batchId = s(batch, "id");
        String actorId = actor.id();
        List<Map<String,Object>> customers = new ArrayList<>();
        long createdCustomers = 0, updatedCustomers = 0;
        long createdDetails = 0, updatedDetails = 0, restoredDetails = 0, unchangedDetails = 0;
        for (Map<String,Object> customer : maps(plan.get("customers"))) {
            boolean newCustomer = boolOf(customer.get("newCustomer"));
            String userName = str(customer.get("userName"));
            String customerId = str(customer.get("customerId"));
            if (newCustomer) {
                customerId = Db.id();
                String kind = str(customer.get("kind"));
                if (kind == null) kind = "personal";
                db.update("INSERT INTO customers(id,organization_id,kind,name,created_by) VALUES(?,?,?,?,?)",
                        customerId, organizationId, kind, userName, actorId);
                createdCustomers++;
            }
            Map<String,Object> card = map(customer.get("card"));
            String cardId = null;
            boolean cardCreated = false;
            boolean summaryUpdated = false;
            boolean changed = newCustomer;
            Map<String,Object> summaryChanges = map(customer.get("summaryChanges"));
            boolean hasDetails = !maps(customer.get("details")).isEmpty();
            if (boolOf(card.get("exists"))) {
                cardId = str(card.get("id"));
                if (!summaryChanges.isEmpty()) {
                    Map<String,Object> current = db.parse(s(db.one("SELECT summary_json FROM customer_source_cards "
                            + "WHERE organization_id=? AND id=?", organizationId, cardId), "summaryJson"));
                    Map<String,Object> merged = merge(current, summaryChanges);
                    db.update("UPDATE customer_source_cards SET summary_json=?,row_version=row_version+1,"
                                    + "updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                            db.json(merged), organizationId, cardId);
                    summaryUpdated = true;
                    changed = true;
                }
            } else if (!summaryChanges.isEmpty() || hasDetails) {
                cardId = Db.id();
                db.update("INSERT INTO customer_source_cards(organization_id,id,customer_id,source_key,summary_json,created_by) "
                                + "VALUES(?,?,?,?,?,?)", organizationId, cardId, customerId, sourceKey,
                        db.json(map(customer.get("summaryAfter"))), actorId);
                cardCreated = true;
                changed = true;
                if (!map(customer.get("summaryAfter")).isEmpty()) summaryUpdated = true;
            }
            upsertAlias(actor, sourceKey, userName, customerId);
            updateRowTargets(organizationId, batchId, customer, customerId, cardId);
            List<Map<String,Object>> detailResults = new ArrayList<>();
            for (Map<String,Object> detail : maps(customer.get("details"))) {
                String action = str(detail.get("action"));
                String detailKey = str(detail.get("detailKey"));
                String detailId = str(detail.get("id"));
                if ("unchanged".equals(action)) {
                    unchangedDetails++;
                    detailResults.add(detailResult(detailKey, detailId, "unchanged"));
                    continue;
                }
                changed = true;
                if ("new".equals(action)) {
                    String id = Db.id();
                    db.update("INSERT INTO customer_source_details(organization_id,id,card_id,detail_key,data_json,created_by) "
                                    + "VALUES(?,?,?,?,?,?)", organizationId, id, cardId, detailKey,
                            db.json(map(detail.get("data"))), actorId);
                    createdDetails++;
                    detailResults.add(detailResult(detailKey, id, "created"));
                } else if ("restore".equals(action)) {
                    db.update("UPDATE customer_source_details SET data_json=?,deleted_at=NULL,deleted_by=NULL,updated_by=?,"
                                    + "row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) "
                                    + "WHERE organization_id=? AND id=?",
                            db.json(map(detail.get("data"))), actorId, organizationId, detailId);
                    restoredDetails++;
                    detailResults.add(detailResult(detailKey, detailId, "restored"));
                } else {
                    Map<String,Object> current = db.parse(s(db.one("SELECT data_json FROM customer_source_details "
                            + "WHERE organization_id=? AND id=?", organizationId, detailId), "dataJson"));
                    Map<String,Object> merged = merge(current, map(detail.get("data")));
                    db.update("UPDATE customer_source_details SET data_json=?,updated_by=?,row_version=row_version+1,"
                                    + "updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                            db.json(merged), actorId, organizationId, detailId);
                    updatedDetails++;
                    detailResults.add(detailResult(detailKey, detailId, "updated"));
                }
            }
            if (!newCustomer && changed) updatedCustomers++;
            Map<String,Object> result = new LinkedHashMap<>();
            result.put("customerId", customerId);
            result.put("userName", userName);
            result.put("created", newCustomer);
            result.put("cardId", cardId);
            result.put("cardCreated", cardCreated);
            result.put("summaryUpdated", summaryUpdated);
            result.put("details", detailResults);
            customers.add(result);
        }
        Map<String,Object> totals = new LinkedHashMap<>();
        totals.put("customers", customers.size());
        totals.put("createdCustomers", createdCustomers);
        totals.put("updatedCustomers", updatedCustomers);
        totals.put("details", createdDetails + updatedDetails + restoredDetails + unchangedDetails);
        totals.put("createdDetails", createdDetails);
        totals.put("updatedDetails", updatedDetails);
        totals.put("restoredDetails", restoredDetails);
        totals.put("unchangedDetails", unchangedDetails);
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("batchId", batchId);
        result.put("status", "confirmed");
        result.put("confirmedAt", clock.instant().toString());
        result.put("confirmedBy", actorId);
        result.put("totals", totals);
        result.put("customers", customers);
        db.update("UPDATE organizations SET customer_business_version=customer_business_version+1 WHERE id=?",
                organizationId);
        db.update("UPDATE crm_import_batches SET status='confirmed',confirmed_at=UTC_TIMESTAMP(6),confirmed_by=?,"
                        + "result_json=?,row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) "
                        + "WHERE organization_id=? AND id=?",
                actorId, db.json(result), organizationId, batchId);
        Map<String,Object> audit = new LinkedHashMap<>();
        audit.put("batchId", batchId);
        audit.put("sourceKey", sourceKey);
        audit.put("fileHash", s(batch, "fileHash"));
        audit.put("sheet", s(batch, "sheetName"));
        audit.put("createdCustomers", createdCustomers);
        audit.put("updatedCustomers", updatedCustomers);
        audit.put("createdDetails", createdDetails);
        audit.put("updatedDetails", updatedDetails);
        db.update("INSERT INTO audit_logs(id,organization_id,actor_id,object_id,action,details_json) "
                        + "VALUES(?,?,?,?,?,?)", Db.id(), organizationId, actorId, batchId,
                "crm.import.confirmed", db.json(audit));
        return result;
    }

    private void updateRowTargets(String organizationId, String batchId, Map<String,Object> customer,
                                  String customerId, String cardId) {
        for (Object value : list(customer.get("rows"))) {
            Integer rowNo = intOrNull(value);
            if (rowNo == null) continue;
            db.update("UPDATE crm_import_rows SET customer_id=?,card_id=?,customer_name=? "
                            + "WHERE organization_id=? AND batch_id=? AND row_no=?",
                    customerId, cardId, str(customer.get("userName")), organizationId, batchId, rowNo);
        }
    }

    private static Map<String,Object> detailResult(String detailKey, String id, String action) {
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("detailKey", detailKey);
        result.put("id", id);
        result.put("action", action);
        return result;
    }

    private void upsertAlias(Actor actor, String sourceKey, String sourceName, String customerId) {
        db.update("INSERT INTO crm_source_customer_aliases(organization_id,source_key,source_name,customer_id,created_by) "
                        + "VALUES(?,?,?,?,?) ON DUPLICATE KEY UPDATE customer_id=VALUES(customer_id),"
                        + "updated_at=UTC_TIMESTAMP(6)",
                actor.organizationId(), sourceKey, sourceName, customerId, actor.id());
    }

    // ---- Preview planning.

    private Map<Integer,String> legacyRecordKeys(String organizationId, String sourceKey, String hash,
                                                 String sheetName, String nameColumn) {
        Map<Integer,String> keys = new HashMap<>();
        Set<Integer> seenRows = new HashSet<>();
        // A legacy key could be shared by multiple sheets. Its latest confirmation identifies
        // the configuration that last used the surviving record.
        for (var row : db.list("SELECT r.row_no,r.detail_key,b.sheet_name,"
                        + "JSON_UNQUOTE(JSON_EXTRACT(b.mapping_json,'$.nameColumn')) AS name_column "
                        + "FROM crm_import_batches b JOIN crm_import_rows r "
                        + "ON b.organization_id=r.organization_id AND b.id=r.batch_id "
                        + "JOIN customer_source_details d "
                        + "ON d.organization_id=r.organization_id AND d.card_id=r.card_id AND d.detail_key=r.detail_key "
                        + "WHERE b.organization_id=? AND b.source_key=? AND b.file_hash=? AND b.status='confirmed' "
                        + "AND JSON_UNQUOTE(JSON_EXTRACT(b.mapping_json,'$.recordColumn'))='' "
                        + "AND BINARY r.detail_key=CONCAT('file_',b.file_hash,'_',r.row_no) "
                        + "ORDER BY b.confirmed_at DESC,b.id DESC,r.row_no", organizationId, sourceKey, hash)) {
            int rowNo = (int) n(row, "rowNo");
            if (seenRows.add(rowNo) && sheetName.equals(s(row, "sheetName")) && nameColumn.equals(s(row, "nameColumn")))
                keys.put(rowNo, s(row, "detailKey"));
        }
        return keys;
    }

    private Map<String,Object> draft(List<CrmCatalog.Field> fields, HeaderCheck headers,
                                     CrmExcelReader.RowValue row, String fallbackKey) {
        Map<String,Object> raw = new LinkedHashMap<>();
        Map<String,Object> kinds = new LinkedHashMap<>();
        Map<String,Integer> cells = new LinkedHashMap<>();
        for (CrmCatalog.Field field : fields) {
            Integer index = headers.indexByField().get(field.key());
            if (index == null || index < 0 || index >= row.cells().size()) continue;
            cells.put(field.key(), index);
            CrmExcelReader.CellValue cell = row.cells().get(index);
            if (cell.empty()) continue;
            raw.put(field.key(), rawValue(field, cell));
            kinds.put(field.key(), kindHint(cell));
        }
        if (fallbackKey != null) {
            raw.put(GENERATED_RECORD_FIELD, fallbackKey);
            kinds.put(GENERATED_RECORD_FIELD, "text");
        }
        Map<String,Object> resolved = new LinkedHashMap<>();
        return buildDraft(fields, headers.matching(), row.rowNo(), raw, kinds, cells, resolved);
    }

    private Map<String,Object> rebuildDraft(List<CrmCatalog.Field> fields, Map<String,Integer> cellIndex,
                                            Map<String,Object> row) {
        Map<String,Object> original = row.get("originalJson") == null ? Map.of() : db.parse(s(row, "originalJson"));
        Map<String,Object> raw = map(original.get("raw"));
        Map<String,Object> kinds = map(original.get("kinds"));
        Map<String,Object> resolved = row.get("resolvedJson") == null ? Map.of() : db.parse(s(row, "resolvedJson"));
        CrmCatalog.Field matching = fields.stream().filter(CrmCatalog.Field::matchingKey).findFirst().orElse(null);
        return buildDraft(fields, matching, (int) n(row, "rowNo"), raw, kinds, cellIndex, resolved);
    }

    private Map<String,Object> buildDraft(List<CrmCatalog.Field> fields, CrmCatalog.Field matching, int rowNo,
                                          Map<String,Object> rawInput, Map<String,Object> kindInput,
                                          Map<String,Integer> cellIndex, Map<String,Object> resolved) {
        Map<String,Object> raw = new LinkedHashMap<>(rawInput);
        Map<String,Object> kinds = new LinkedHashMap<>(kindInput);
        List<Map<String,Object>> issues = new ArrayList<>();
        List<Map<String,Object>> warnings = new ArrayList<>();
        Map<String,Object> overrides = resolved.get("fields") instanceof Map<?,?> value ? map(value) : Map.of();
        for (var entry : overrides.entrySet()) {
            CrmCatalog.Field field = field(fields, entry.getKey());
            if (field == null) {
                issues.add(issue(rowNo, "INVALID_OVERRIDE", "修正字段不存在：" + entry.getKey(), null, null,
                        cell(field, rowNo, cellIndex)));
                continue;
            }
            if (field.matchingKey()) {
                issues.add(issue(rowNo, "USER_NAME_NOT_OVERRIDABLE", "客户名称不能通过行处理修改",
                        field.key(), field.header(), cell(field, rowNo, cellIndex)));
                continue;
            }
            if (entry.getValue() == null) {
                raw.remove(entry.getKey());
                kinds.remove(entry.getKey());
            } else {
                raw.put(entry.getKey(), String.valueOf(entry.getValue()));
                kinds.put(entry.getKey(), "text");
            }
        }
        String userName = matching == null ? "" : Objects.toString(raw.get(matching.key()), "").strip();
        if (userName.isEmpty())
            issues.add(issue(rowNo, "EMPTY_USER_NAME", "用户名称不能为空",
                    matching == null ? null : matching.key(), matching == null ? null : matching.header(),
                    matching == null ? "B" + rowNo : cell(matching, rowNo, cellIndex)));
        else if (userName.length() > 200)
            issues.add(issue(rowNo, "USER_NAME_TOO_LONG", "用户名称最多 200 字",
                    matching == null ? null : matching.key(), matching == null ? null : matching.header(),
                    matching == null ? "B" + rowNo : cell(matching, rowNo, cellIndex)));

        Map<String,Object> values = new LinkedHashMap<>();
        for (CrmCatalog.Field field : fields) {
            if (field.matchingKey()) {
                if (!userName.isEmpty()) values.put(field.key(), userName);
                continue;
            }
            Object value = raw.get(field.key());
            if (value == null || value.toString().isBlank()) continue;
            String text = value.toString().strip();
            if (field.readOnly()) {
                values.put(field.key(), text);
                continue;
            }
            Normalized normalized = normalize(field, text, Objects.toString(kinds.get(field.key()), "text"),
                    rowNo, cell(field, rowNo, cellIndex));
            if (normalized.issue() != null) issues.add(normalized.issue());
            for (String warning : normalized.warnings()) warnings.add(warning(field, warning, rowNo));
            if (normalized.value() != null) values.put(field.key(), normalized.value());
        }

        CrmCatalog.Field detailKeyField = fields.stream().filter(CrmCatalog.Field::detailKey).findFirst().orElse(null);
        String detailKey = detailKeyField == null ? null : Objects.toString(values.get(detailKeyField.key()), "").strip();
        if (detailKeyField != null && detailKey.isEmpty()) {
            boolean detailValuePresent = fields.stream().anyMatch(field -> "detail".equals(field.section())
                    && field.importColumn() && !field.readOnly() && !field.detailKey()
                    && values.get(field.key()) != null && !values.get(field.key()).toString().isBlank());
            if (detailValuePresent)
                issues.add(issue(rowNo, "DETAIL_KEY_REQUIRED", "该行有明细内容但没有" + detailKeyField.header(),
                        detailKeyField.key(), detailKeyField.header(), cell(detailKeyField, rowNo, cellIndex)));
            detailKey = null;
        } else if (detailKey != null && detailKey.length() > 120) {
            issues.add(issue(rowNo, "DETAIL_KEY_TOO_LONG", detailKeyField.header() + "最多 120 字",
                    detailKeyField.key(), detailKeyField.header(), cell(detailKeyField, rowNo, cellIndex)));
            detailKey = null;
        }
        Map<String,Object> original = new LinkedHashMap<>();
        original.put("userName", userName);
        original.put("raw", raw);
        original.put("kinds", kinds);
        original.put("fields", values);
        original.put("warnings", warnings.stream().map(item -> item.get("code") + ":" + item.get("field")).toList());
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("rowNo", rowNo);
        result.put("userName", userName);
        result.put("raw", raw);
        result.put("kinds", kinds);
        result.put("values", values);
        result.put("detailKey", detailKey);
        result.put("issues", issues);
        result.put("warnings", warnings);
        result.put("original", original);
        result.put("resolved", resolved);
        return result;
    }

    private PlanResult computePlan(String organizationId, CrmCatalog.Source source,
                                   List<CrmCatalog.Field> fields, List<Map<String,Object>> drafts,
                                   Map<String,Integer> cellIndex) {
        List<Map<String,Object>> planCustomers = new ArrayList<>();
        List<Map<String,Object>> displayCustomers = new ArrayList<>();
        List<Map<String,Object>> allIssues = new ArrayList<>();
        List<Map<String,Object>> allWarnings = new ArrayList<>();
        Map<Integer,Map<String,Object>> rowStates = new LinkedHashMap<>();
        Set<String> plannedRecords = new HashSet<>();
        Map<String,List<Map<String,Object>>> grouped = new LinkedHashMap<>();
        for (Map<String,Object> draft : drafts) {
            String userName = str(draft.get("userName"));
            if (userName != null && !userName.isBlank())
                grouped.computeIfAbsent(userName, key -> new ArrayList<>()).add(draft);
            for (Map<String,Object> warning : maps(draft.get("warnings"))) allWarnings.add(warning);
        }
        for (var group : grouped.entrySet()) {
            String userName = group.getKey();
            List<Map<String,Object>> rows = group.getValue();
            List<Map<String,Object>> valid = rows.stream()
                    .filter(row -> maps(row.get("issues")).isEmpty()).toList();
            List<Map<String,Object>> groupIssues = new ArrayList<>();
            String targetCustomerId = null;
            String kind = null;
            boolean newCustomer = false;
            String action = "unchanged";
            if (valid.isEmpty()) continue;

            Map<String,List<Map<String,Object>>> detailGroups = new LinkedHashMap<>();
            Map<String,List<Map<String,Object>>> ownersByKey = new HashMap<>();
            for (var row : valid) {
                String key = str(row.get("detailKey"));
                if (key == null || key.isBlank()) continue;
                detailGroups.computeIfAbsent(key, ignored -> new ArrayList<>()).add(row);
                ownersByKey.computeIfAbsent(key, value -> recordOwners(organizationId, source.key(), value));
            }

            String resolvedCustomer = null;
            String resolvedKind = null;
            Set<String> resolvedCustomers = new LinkedHashSet<>();
            for (Map<String,Object> row : valid) {
                Map<String,Object> resolved = map(row.get("resolved"));
                if (resolved.get("customerId") != null) resolvedCustomers.add(str(resolved.get("customerId")));
                if (resolvedKind == null && resolved.get("newCustomerKind") != null)
                    resolvedKind = str(resolved.get("newCustomerKind"));
            }
            if (resolvedCustomers.size() > 1) {
                groupIssues.add(issue(firstRow(valid), "RESOLUTION_CONFLICT", "同一客户的多行选择了不同客户",
                        null, null, null));
            } else if (resolvedCustomers.size() == 1) {
                resolvedCustomer = resolvedCustomers.iterator().next();
            }
            List<Map<String,Object>> current = customersByName(organizationId, userName);
            var match = customerMatch(organizationId, source.key(), userName, current);
            String alias = str(match.get("alias"));
            if (resolvedCustomer != null) {
                String selected = resolvedCustomer;
                boolean ownsSelectedRecord = valid.stream().anyMatch(row -> {
                    String key = str(row.get("detailKey"));
                    return selected.equals(map(row.get("resolved")).get("customerId"))
                            && ownersByKey.getOrDefault(key, List.of()).stream()
                                    .anyMatch(owner -> selected.equals(s(owner, "customerId")));
                });
                var resolvedRow = lookupCandidate(organizationId, selected);
                if (resolvedRow == null ||
                        (!map(match.get("candidates")).containsKey(selected) && !ownsSelectedRecord)) {
                    groupIssues.add(issue(firstRow(valid), "CUSTOMER_NOT_FOUND", "选择处理的客户不存在",
                            null, null, null));
                } else {
                    targetCustomerId = resolvedCustomer;
                    kind = s(resolvedRow, "kind");
                }
            } else if (current.size() > 1) {
                List<Map<String,Object>> candidates = new ArrayList<>(current.stream().map(this::candidate).toList());
                if (alias != null && current.stream().noneMatch(row -> alias.equals(s(row, "id")))) {
                    var historical = lookupCandidate(organizationId, alias);
                    if (historical != null) candidates.add(candidate(historical));
                }
                groupIssues.add(issue(firstRow(valid), "AMBIGUOUS_CUSTOMER",
                        "用户名称匹配到多个客户，请选择要导入的客户", null, null, null,
                        candidates));
            } else if (current.size() == 1) {
                String currentId = s(current.getFirst(), "id");
                if (alias != null && !alias.equals(currentId)) {
                    List<Map<String,Object>> candidates = new ArrayList<>();
                    candidates.add(candidate(current.getFirst()));
                    var aliasRow = db.find("SELECT id,kind,name,phone,email FROM customers WHERE organization_id=? AND id=?",
                            organizationId, alias);
                    if (aliasRow != null) candidates.add(candidate(aliasRow));
                    groupIssues.add(issue(firstRow(valid), "ALIAS_CONFLICT",
                            "当前名称与来源历史匹配指向不同客户，请选择要导入的客户", null, null, null, candidates));
                } else {
                    targetCustomerId = currentId;
                    kind = s(current.getFirst(), "kind");
                }
            } else if (alias != null) {
                var aliasRow = db.find("SELECT id,kind FROM customers WHERE organization_id=? AND id=?",
                        organizationId, alias);
                if (aliasRow == null) {
                    groupIssues.add(issue(firstRow(valid), "CUSTOMER_NOT_FOUND", "来源历史匹配的客户不存在",
                            null, null, null));
                } else {
                    targetCustomerId = alias;
                    kind = s(aliasRow, "kind");
                }
            } else {
                newCustomer = true;
                kind = resolvedKind != null ? resolvedKind : source.defaultCustomerKind();
                if (kind == null || kind.isBlank()) kind = "personal";
            }

            Map<String,Object> cardRow = null;
            if (!newCustomer && targetCustomerId != null) {
                cardRow = db.find("SELECT * FROM customer_source_cards WHERE organization_id=? AND customer_id=? "
                        + "AND source_key=?", organizationId, targetCustomerId, source.key());
            }
            Map<String,Object> summaryBefore = cardRow == null ? new LinkedHashMap<>()
                    : db.parse(s(cardRow, "summaryJson"));
            Map<String,Object> summaryValues = new LinkedHashMap<>();
            for (CrmCatalog.Field field : fields) {
                if (!"summary".equals(field.section()) || !field.importColumn() || field.readOnly()
                        || field.matchingKey()) continue;
                List<Object> distinct = distinct(valid, field.key());
                if (distinct.size() > 1) {
                    List<Integer> rowNumbers = rowsWith(valid, field.key());
                    groupIssues.add(issue(rowNumbers.getFirst(), "SUMMARY_CONFLICT",
                            "同一客户的" + field.header() + "出现不同值，请修正后重新预览",
                            field.key(), field.header(), cell(field, rowNumbers.getFirst(), cellIndex), rowNumbers));
                } else if (distinct.size() == 1) {
                    summaryValues.put(field.key(), distinct.getFirst());
                }
            }
            Map<String,Object> summaryChanges = new LinkedHashMap<>();
            for (var entry : summaryValues.entrySet()) {
                CrmCatalog.Field field = field(fields, entry.getKey());
                if (!sameValue(field, summaryBefore.get(entry.getKey()), entry.getValue()))
                    summaryChanges.put(entry.getKey(), entry.getValue());
            }
            Map<String,Object> summaryAfter = merge(summaryBefore, summaryChanges);
            List<Map<String,Object>> summaryDiff = diff(fields, "summary", summaryBefore, summaryAfter);

            List<Map<String,Object>> detailPlans = new ArrayList<>();
            List<Map<String,Object>> detailDisplay = new ArrayList<>();
            CrmCatalog.Field detailKeyField = fields.stream().filter(CrmCatalog.Field::detailKey).findFirst().orElse(null);
            for (var detailGroup : detailGroups.entrySet()) {
                String detailKey = detailGroup.getKey();
                List<Map<String,Object>> detailRows = detailGroup.getValue();
                Map<String,Object> detailValues = new LinkedHashMap<>();
                if (!GENERATED_RECORD_FIELD.equals(detailKeyField.key())) {
                    detailValues.put(detailKeyField.key(), detailKey);
                }
                for (CrmCatalog.Field field : fields) {
                    if (!"detail".equals(field.section()) || !field.importColumn() || field.readOnly()
                            || field.detailKey()) continue;
                    List<Object> distinct = distinct(detailRows, field.key());
                    if (distinct.size() > 1) {
                        if ("goods_info".equals(field.key())) {
                            detailValues.put(field.key(), String.join("\n", distinct.stream()
                                    .map(String::valueOf).toList()));
                        } else {
                            List<Integer> rowNumbers = rowsWith(detailRows, field.key());
                            groupIssues.add(issue(rowNumbers.getFirst(), "DETAIL_CONFLICT",
                                    "同一明细的" + field.header() + "出现不同值，请修正后重新预览",
                                    field.key(), field.header(), cell(field, rowNumbers.getFirst(), cellIndex),
                                    rowNumbers));
                        }
                    } else if (distinct.size() == 1) {
                        detailValues.put(field.key(), distinct.getFirst());
                    }
                }
                Map<String,Object> existing = null;
                if (cardRow != null) {
                    existing = db.find("SELECT * FROM customer_source_details WHERE organization_id=? AND card_id=? "
                                    + "AND detail_key=?", organizationId, s(cardRow, "id"), detailKey);
                }
                var owners = ownersByKey.get(detailKey);
                int rowNo = firstRow(detailRows);
                String target = targetCustomerId;
                if (!plannedRecords.add(detailKey)) {
                    groupIssues.add(issue(rowNo, "DETAIL_CONFLICT",
                            "同一明细出现在不同客户名称下，请核对后重新预览",
                            detailKeyField.key(), detailKeyField.header(), cell(detailKeyField, rowNo, cellIndex)));
                }
                if ((newCustomer || targetCustomerId != null) &&
                        owners.stream().anyMatch(owner -> !Objects.equals(s(owner, "customerId"), target))) {
                    var owner = owners.size() == 1 ? lookupCandidate(organizationId, s(owners.getFirst(), "customerId")) : null;
                    groupIssues.add(issue(rowNo, "SOURCE_OWNERSHIP_CONFLICT",
                            "明细「" + detailKey + "」已属于其他客户",
                            detailKeyField.key(), detailKeyField.header(), cell(detailKeyField, rowNo, cellIndex),
                            owner == null ? List.of() : List.of(candidate(owner))));
                }
                Map<String,Object> before = existing == null ? new LinkedHashMap<>()
                        : db.parse(s(existing, "dataJson"));
                Map<String,Object> after = merge(before, detailValues);
                Map<String,Object> changes = new LinkedHashMap<>();
                for (var entry : detailValues.entrySet()) {
                    CrmCatalog.Field field = field(fields, entry.getKey());
                    if (!sameValue(field, before.get(entry.getKey()), entry.getValue()))
                        changes.put(entry.getKey(), entry.getValue());
                }
                String detailAction;
                if (existing == null) detailAction = "new";
                else if (existing.get("deletedAt") != null) detailAction = "restore";
                else if (!changes.isEmpty()) detailAction = "updated";
                else detailAction = "unchanged";
                Map<String,Object> detailPlan = new LinkedHashMap<>();
                detailPlan.put("detailKey", detailKey);
                detailPlan.put("owners", owners);
                detailPlan.put("action", detailAction);
                detailPlan.put("id", existing == null ? null : s(existing, "id"));
                detailPlan.put("rowVersion", existing == null ? null : n(existing, "rowVersion"));
                detailPlan.put("deleted", existing != null && existing.get("deletedAt") != null);
                detailPlan.put("data", switch (detailAction) {
                    case "new" -> detailValues;
                    case "restore" -> after;
                    case "updated" -> changes;
                    default -> Map.of();
                });
                detailPlan.put("before", displayMap(fields, "detail", before));
                detailPlan.put("after", displayMap(fields, "detail", after));
                detailPlan.put("changes", diff(fields, "detail", before, after));
                detailPlan.put("rows", rowsOf(detailRows));
                detailPlan.put("rowNumbers", rowsOf(detailRows));
                detailPlans.add(detailPlan);
                Map<String,Object> detailDisplayItem = new LinkedHashMap<>(detailPlan);
                detailDisplayItem.remove("owners");
                detailDisplay.add(detailDisplayItem);
            }

            if (!groupIssues.isEmpty()) action = "conflict";
            else if (newCustomer) action = "new";
            else if (!summaryChanges.isEmpty() || detailPlans.stream()
                    .anyMatch(detail -> !"unchanged".equals(detail.get("action")))) action = "updated";
            else action = "unchanged";

            Map<String,Object> card = new LinkedHashMap<>();
            card.put("exists", cardRow != null);
            card.put("id", cardRow == null ? null : s(cardRow, "id"));
            card.put("rowVersion", cardRow == null ? null : n(cardRow, "rowVersion"));

            Map<String,Object> customerPlan = new LinkedHashMap<>();
            customerPlan.put("userName", userName);
            customerPlan.put("action", action);
            customerPlan.put("customerId", targetCustomerId);
            customerPlan.put("kind", kind);
            customerPlan.put("newCustomer", newCustomer);
            customerPlan.put("customerMatch", match);
            customerPlan.put("card", card);
            customerPlan.put("summaryBefore", summaryBefore);
            customerPlan.put("summaryAfter", summaryAfter);
            customerPlan.put("summaryChanges", summaryChanges);
            customerPlan.put("details", detailPlans);
            customerPlan.put("rows", rowsOf(valid));
            customerPlan.put("issues", groupIssues);
            planCustomers.add(customerPlan);

            Map<String,Object> display = new LinkedHashMap<>();
            display.put("userName", userName);
            display.put("action", action);
            display.put("customerId", targetCustomerId);
            display.put("kind", kind);
            display.put("newCustomer", newCustomer);
            display.put("rows", rowsOf(valid));
            Map<String,Object> summary = new LinkedHashMap<>();
            summary.put("action", !groupIssues.isEmpty() ? "conflict"
                    : cardRow == null && (!summaryChanges.isEmpty() || !detailPlans.isEmpty()) ? "new"
                    : summaryChanges.isEmpty() ? "unchanged" : "updated");
            summary.put("before", displayMap(fields, "summary", summaryBefore));
            summary.put("after", displayMap(fields, "summary", summaryAfter));
            summary.put("changes", summaryDiff);
            display.put("summary", summary);
            display.put("details", detailDisplay);
            display.put("issues", groupIssues);
            displayCustomers.add(display);
            allIssues.addAll(groupIssues);
        }

        int blocking = allIssues.size();
        for (Map<String,Object> draft : drafts) blocking += maps(draft.get("issues")).size();

        Map<String,Object> totals = totals(planCustomers, drafts, allIssues);
        Map<String,Object> plan = new LinkedHashMap<>();
        plan.put("sourceKey", source.key());
        plan.put("templateVersion", source.rowVersion());
        plan.put("blocking", blocking);
        plan.put("customers", planCustomers);
        Map<String,Object> preview = new LinkedHashMap<>();
        preview.put("sourceKey", source.key());
        preview.put("sourceName", source.name());
        preview.put("templateVersion", source.rowVersion());
        preview.put("status", "preview");
        preview.put("confirmable", blocking == 0);
        preview.put("totals", totals);
        preview.put("customers", displayCustomers);
        preview.put("issues", allIssues);
        preview.put("warnings", allWarnings);
        preview.put("expiresAt", clock.instant().plus(PREVIEW_TTL).toString());

        List<Map<String,Object>> rowIssues = new ArrayList<>();
        for (Map<String,Object> draft : drafts) {
            for (Map<String,Object> issue : maps(draft.get("issues"))) rowIssues.add(issue);
        }
        if (!rowIssues.isEmpty()) preview.put("rowIssues", rowIssues);
        rowStates(drafts, planCustomers, rowStates);
        return new PlanResult(plan, preview, rowStates, blocking);
    }

    private void rowStates(List<Map<String,Object>> drafts, List<Map<String,Object>> plans,
                           Map<Integer,Map<String,Object>> states) {
        Map<String,Map<String,Object>> byUser = new LinkedHashMap<>();
        for (Map<String,Object> plan : plans) byUser.put(str(plan.get("userName")), plan);
        Set<String> conflictCodes = Set.of("AMBIGUOUS_CUSTOMER", "ALIAS_CONFLICT", "SUMMARY_CONFLICT",
                "DETAIL_CONFLICT", "SOURCE_OWNERSHIP_CONFLICT", "RESOLUTION_CONFLICT", "CUSTOMER_NOT_FOUND");
        for (Map<String,Object> draft : drafts) {
            int rowNo = (int) n(draft, "rowNo");
            String userName = str(draft.get("userName"));
            List<Map<String,Object>> issues = maps(draft.get("issues"));
            Map<String,Object> plan = byUser.get(userName);
            String status;
            String message = "";
            if (!issues.isEmpty()) {
                status = issues.stream().anyMatch(issue -> conflictCodes.contains(str(issue.get("code"))))
                        ? "conflict" : "error";
                message = messages(issues);
            } else if (plan == null) {
                status = "error";
                message = "该行没有可导入的客户";
            } else if ("conflict".equals(plan.get("action"))) {
                status = "conflict";
                message = messages(maps(plan.get("issues")));
            } else {
                String detailAction = null;
                String detailKey = str(draft.get("detailKey"));
                for (Map<String,Object> detail : maps(plan.get("details")))
                    if (Objects.equals(detailKey, detail.get("detailKey")))
                        detailAction = str(detail.get("action"));
                if (boolOf(plan.get("newCustomer"))) status = "new";
                else if ("new".equals(detailAction)) status = "new";
                else if ("updated".equals(detailAction) || "restore".equals(detailAction)) status = "updated";
                else if (!map(plan.get("summaryChanges")).isEmpty()) status = "updated";
                else status = "unchanged";
            }
            Map<String,Object> state = new LinkedHashMap<>();
            state.put("customerId", plan == null || !issues.isEmpty() ? null : str(plan.get("customerId")));
            Map<String,Object> card = plan == null ? Map.of() : map(plan.get("card"));
            state.put("cardId", plan == null || !issues.isEmpty() ? null : str(card.get("id")));
            state.put("customerName", userName);
            state.put("detailKey", draft.get("detailKey"));
            state.put("status", status);
            state.put("message", message.length() > 400 ? message.substring(0, 400) : message);
            states.put(rowNo, state);
        }
    }

    private static String messages(List<Map<String,Object>> issues) {
        return String.join("；", issues.stream().map(issue -> str(issue.get("message"))).toList());
    }

    private Map<String,Object> totals(List<Map<String,Object>> plans, List<Map<String,Object>> drafts,
                                      List<Map<String,Object>> issues) {
        Map<String,Object> totals = new LinkedHashMap<>();
        totals.put("customers", plans.size());
        totals.put("newCustomers", plans.stream().filter(plan -> "new".equals(plan.get("action"))).count());
        totals.put("updatedCustomers", plans.stream().filter(plan -> "updated".equals(plan.get("action"))).count());
        totals.put("unchangedCustomers", plans.stream().filter(plan -> "unchanged".equals(plan.get("action"))).count());
        totals.put("conflictCustomers", plans.stream().filter(plan -> "conflict".equals(plan.get("action"))).count());
        List<Map<String,Object>> details = new ArrayList<>();
        for (Map<String,Object> plan : plans) details.addAll(maps(plan.get("details")));
        totals.put("details", details.size());
        totals.put("newDetails", details.stream().filter(detail -> "new".equals(detail.get("action"))).count());
        totals.put("updatedDetails", details.stream().filter(detail -> "updated".equals(detail.get("action"))).count());
        totals.put("restoredDetails", details.stream().filter(detail -> "restore".equals(detail.get("action"))).count());
        totals.put("unchangedDetails", details.stream().filter(detail -> "unchanged".equals(detail.get("action"))).count());
        totals.put("rows", drafts.size());
        totals.put("errors", drafts.stream().filter(draft -> !maps(draft.get("issues")).isEmpty()).count());
        totals.put("conflicts", issues.size());
        return totals;
    }

    private void updateRowStates(Actor actor, String batchId, Map<Integer,Map<String,Object>> states) {
        for (var entry : states.entrySet()) {
            Map<String,Object> state = entry.getValue();
            db.update("UPDATE crm_import_rows SET customer_id=?,card_id=?,customer_name=?,detail_key=?,status=?,message=? "
                            + "WHERE organization_id=? AND batch_id=? AND row_no=?",
                    state.get("customerId"), state.get("cardId"), state.get("customerName"),
                    state.get("detailKey"), state.get("status"), state.get("message"),
                    actor.organizationId(), batchId, entry.getKey());
        }
    }

    private void insertBatch(Actor actor, Map<String,Object> batch) {
        CrmCatalog.Source source = (CrmCatalog.Source) batch.get("source");
        db.update("INSERT INTO crm_import_batches(id,organization_id,source_key,template_version,status,file_name,"
                        + "file_hash,sheet_name,mapping_json,created_by) VALUES(?,?,?,?,?,?,?,?,?,?)",
                s(batch, "id"), actor.organizationId(), source.key(), source.rowVersion(), s(batch, "status"),
                s(batch, "fileName"), s(batch, "hash"), s(batch, "sheet"), db.json(batch.get("mapping")), actor.id());
    }

    private void updateBatchFailure(String organizationId, String batchId, Map<String,Object> error) {
        // A failed parse keeps its error and remains unconfirmable; no rows are created.
        db.update("UPDATE crm_import_batches SET error_json=?,row_version=row_version+1,updated_at=UTC_TIMESTAMP(6) "
                + "WHERE organization_id=? AND id=?", db.json(error), organizationId, batchId);
    }

    private void updateBatchPlan(String organizationId, String batchId, PlanResult result) {
        db.update("UPDATE crm_import_batches SET preview_json=?,plan_json=?,row_version=row_version+1,"
                        + "updated_at=UTC_TIMESTAMP(6) WHERE organization_id=? AND id=?",
                db.json(result.preview()), db.json(result.plan()), organizationId, batchId);
    }

    private void insertRow(Actor actor, String batchId, Map<String,Object> draft) {
        db.update("INSERT INTO crm_import_rows(id,organization_id,batch_id,row_no,status,original_json,resolved_json) "
                        + "VALUES(?,?,?,?,?,?,?)", Db.id(), actor.organizationId(), batchId, n(draft, "rowNo"),
                "unchanged", db.json(draft.get("original")),
                map(draft.get("resolved")).isEmpty() ? null : db.json(draft.get("resolved")));
    }

    private Map<String,Object> batchView(Actor actor, String batchId) {
        var row = db.find("SELECT b.*,s.name AS source_name,COALESCE(u.display_name,au.display_name) AS creator_name,"
                        + "COALESCE(cu.display_name,acu.display_name) AS confirmer_name FROM crm_import_batches b "
                        + "JOIN customer_sources s ON s.source_key=b.source_key "
                        + "LEFT JOIN users u ON u.organization_id=b.organization_id AND u.id=b.created_by "
                        + "LEFT JOIN admin_accounts au ON au.organization_id=b.organization_id AND au.id=b.created_by "
                        + "LEFT JOIN users cu ON cu.organization_id=b.organization_id AND cu.id=b.confirmed_by "
                        + "LEFT JOIN admin_accounts acu ON acu.organization_id=b.organization_id AND acu.id=b.confirmed_by "
                        + "WHERE b.organization_id=? AND b.id=?", actor.organizationId(), batchId);
        if (row == null) throw new ApiException(404, "IMPORT_BATCH_NOT_FOUND", "导入批次不存在");
        if (actor.administrator() && !actor.id().equals(s(row, "createdBy")))
            throw new ApiException(404, "IMPORT_BATCH_NOT_FOUND", "导入批次不存在");
        Map<String,Object> preview = row.get("previewJson") == null ? null : db.parse(s(row, "previewJson"));
        Map<String,Object> result = row.get("resultJson") == null ? null : db.parse(s(row, "resultJson"));
        Map<String,Object> error = row.get("errorJson") == null ? null : db.parse(s(row, "errorJson"));
        Map<String,Object> view = new LinkedHashMap<>();
        view.put("id", s(row, "id"));
        view.put("sourceKey", s(row, "sourceKey"));
        view.put("sourceName", s(row, "sourceName"));
        view.put("templateVersion", n(row, "templateVersion"));
        view.put("status", s(row, "status"));
        view.put("fileName", s(row, "fileName"));
        view.put("fileHash", s(row, "fileHash"));
        view.put("sheet", s(row, "sheetName"));
        view.put("mapping", row.get("mappingJson") == null ? null : db.parse(s(row, "mappingJson")));
        view.put("createdBy", s(row, "createdBy"));
        view.put("creatorName", s(row, "creatorName"));
        view.put("createdAt", s(row, "createdAt"));
        view.put("confirmedAt", s(row, "confirmedAt"));
        view.put("confirmedBy", s(row, "confirmedBy"));
        view.put("confirmerName", s(row, "confirmerName"));
        view.put("rowVersion", n(row, "rowVersion"));
        view.put("expiresAt", expiresAt(row).toString());
        view.put("confirmable", "preview".equals(s(row, "status"))
                && preview != null && Boolean.TRUE.equals(preview.get("confirmable")));
        view.put("preview", preview);
        view.put("error", error);
        view.put("result", result);
        List<Map<String,Object>> rows = new ArrayList<>();
        for (var item : db.list("SELECT * FROM crm_import_rows WHERE organization_id=? AND batch_id=? ORDER BY row_no",
                actor.organizationId(), batchId)) {
            Map<String,Object> node = new LinkedHashMap<>();
            node.put("rowNo", n(item, "rowNo"));
            node.put("customerId", s(item, "customerId"));
            node.put("cardId", s(item, "cardId"));
            node.put("customerName", s(item, "customerName"));
            node.put("detailKey", s(item, "detailKey"));
            node.put("status", s(item, "status"));
            node.put("message", s(item, "message"));
            node.put("original", item.get("originalJson") == null ? null : db.parse(s(item, "originalJson")));
            node.put("resolved", item.get("resolvedJson") == null ? null : db.parse(s(item, "resolvedJson")));
            rows.add(node);
        }
        view.put("rows", rows);
        return view;
    }

    private Map<String,Object> loadBatch(Actor actor, String batchId) {
        var row = db.find("SELECT * FROM crm_import_batches WHERE organization_id=? AND id=?",
                actor.organizationId(), batchId);
        if (row == null) throw new ApiException(404, "IMPORT_BATCH_NOT_FOUND", "导入批次不存在");
        if (actor.administrator() && !actor.id().equals(s(row, "createdBy")))
            throw new ApiException(404, "IMPORT_BATCH_NOT_FOUND", "导入批次不存在");
        return row;
    }

    private void requirePreviewStatus(Map<String,Object> batch) {
        String status = s(batch, "status");
        if ("confirmed".equals(status))
            throw new ApiException(409, "IMPORT_ALREADY_CONFIRMED", "该批次已确认，不能重复提交");
        if ("discarded".equals(status))
            throw new ApiException(409, "IMPORT_BATCH_DISCARDED", "该批次已作废");
        if ("failed".equals(status))
            throw new ApiException(409, "IMPORT_BATCH_FAILED", "该批次存在无法导入的问题，请修正后重新预览");
        if (!"preview".equals(status))
            throw new ApiException(409, "IMPORT_BATCH_STATE", "该批次当前不可处理");
    }

    private void requireFresh(Map<String,Object> batch) {
        if (clock.instant().isAfter(expiresAt(batch)))
            throw new ApiException(409, "IMPORT_PREVIEW_EXPIRED", "预览已过期，请重新选择文件并预览");
    }

    private Instant expiresAt(Map<String,Object> batch) {
        String createdAt = s(batch, "createdAt");
        try {
            return Instant.parse(createdAt).plus(PREVIEW_TTL);
        } catch (DateTimeParseException ignored) {
            return clock.instant().plus(PREVIEW_TTL);
        }
    }

    // ---- Header and normalization helpers.

    private record HeaderCheck(Map<String,Integer> indexByField, Map<String,Integer> indexByHeader,
                               CrmCatalog.Field matching, List<Map<String,Object>> fatal,
                               List<Map<String,Object>> warnings) {}

    private HeaderCheck checkHeaders(List<CrmCatalog.Field> fields, List<String> headers) {
        List<Map<String,Object>> fatal = new ArrayList<>();
        List<Map<String,Object>> warnings = new ArrayList<>();
        Map<String,Integer> indexByHeader = new LinkedHashMap<>();
        Map<String,Integer> indexByField = new LinkedHashMap<>();
        List<CrmCatalog.Field> importFields = orderedFields(fields);
        Map<String,Integer> templatePosition = new LinkedHashMap<>();
        for (int i = 0; i < importFields.size(); i++) templatePosition.put(importFields.get(i).key(), i);
        CrmCatalog.Field matching = importFields.stream().filter(CrmCatalog.Field::matchingKey).findFirst().orElse(null);
        if (headers.isEmpty()) {
            fatal.add(headerIssue("EMPTY_HEADER", "工作表第一行没有任何表头", null, null, "A1"));
            return new HeaderCheck(indexByField, indexByHeader, matching, fatal, warnings);
        }
        Set<Integer> duplicateIndexes = new LinkedHashSet<>();
        for (int i = 0; i < headers.size(); i++) {
            String header = headers.get(i);
            if (header == null || header.isBlank()) {
                fatal.add(headerIssue("EMPTY_HEADER", "第 " + CrmExcelReader.column(i + 1) + " 列表头为空",
                        null, null, CrmExcelReader.column(i + 1) + "1"));
                continue;
            }
            if (indexByHeader.containsKey(header)) {
                int first = indexByHeader.get(header);
                if (duplicateIndexes.add(first)) {
                    fatal.add(headerIssue("DUPLICATE_HEADER", "表头「" + header + "」重复",
                            header, header, CrmExcelReader.column(first + 1) + "1"));
                }
                duplicateIndexes.add(i);
                fatal.add(headerIssue("DUPLICATE_HEADER", "表头「" + header + "」重复",
                        header, header, CrmExcelReader.column(i + 1) + "1"));
            } else {
                indexByHeader.put(header, i);
            }
        }
        if (matching == null) {
            fatal.add(headerIssue("TEMPLATE_MATCHING_KEY_MISSING", "来源模板未定义用户名称匹配字段", null, null, "B1"));
        } else if (!headers.get(1 < headers.size() ? 1 : 0).equals(matching.header())) {
            String actual = headers.size() > 1 ? headers.get(1) : "";
            fatal.add(headerIssue("HEADER_MISMATCH",
                    "第二列必须是「" + matching.header() + "」，当前是「" + actual + "」",
                    matching.key(), matching.header(), "B1"));
        }
        for (CrmCatalog.Field field : importFields) {
            Integer index = indexByHeader.get(field.header());
            if (index != null) {
                indexByField.put(field.key(), index);
                continue;
            }
            String cell = CrmExcelReader.column(templatePosition.getOrDefault(field.key(), 1) + 1) + "1";
            if (field.required() || field.matchingKey() || field.detailKey())
                fatal.add(headerIssue("MISSING_COLUMN", "缺少必需列：" + field.header(), field.key(), field.header(), cell));
            else
                warnings.add(headerIssue("MISSING_OPTIONAL_COLUMN", "缺少可选列：" + field.header(),
                        field.key(), field.header(), cell));
        }
        for (int i = 0; i < headers.size(); i++) {
            String header = headers.get(i);
            if (header == null || header.isBlank()) continue;
            boolean known = importFields.stream().anyMatch(field -> field.header().equals(header));
            if (!known)
                warnings.add(headerIssue("UNKNOWN_COLUMN", "模板未定义该列，导入时忽略：" + header,
                        null, header, CrmExcelReader.column(i + 1) + "1"));
        }
        return new HeaderCheck(indexByField, indexByHeader, matching, fatal, warnings);
    }

    private Map<String,Object> fatalError(List<Map<String,Object>> issues, Map<String,Object> extra) {
        Map<String,Object> error = new LinkedHashMap<>();
        error.put("code", "HEADER_INVALID");
        error.put("message", "工作簿表头或内容不符合来源模板");
        List<Map<String,Object>> all = new ArrayList<>(issues);
        if (extra != null) all.add(extra);
        error.put("issues", all);
        return error;
    }

    private Map<String,Object> emptyWorkbookIssue(String sheet) {
        return headerIssue("EMPTY_WORKBOOK", "工作表「" + sheet + "」没有数据行", null, null, "A2");
    }

    private static Map<String,Object> headerIssue(String code, String message, String field, String header, String cell) {
        Map<String,Object> issue = new LinkedHashMap<>();
        issue.put("code", code);
        issue.put("message", message);
        if (field != null) issue.put("field", field);
        if (header != null) issue.put("header", header);
        issue.put("cell", cell);
        return issue;
    }

    private static Map<String,Object> issue(int rowNo, String code, String message, String field, String header,
                                            String cell) {
        Map<String,Object> issue = headerIssue(code, message, field, header, cell);
        issue.put("rowNo", rowNo);
        return issue;
    }

    private static Map<String,Object> issue(int rowNo, String code, String message, String field, String header,
                                            String cell, List<?> details) {
        Map<String,Object> issue = issue(rowNo, code, message, field, header, cell);
        issue.put("details", details);
        return issue;
    }

    private static Map<String,Object> warning(CrmCatalog.Field field, String code, int rowNo) {
        Map<String,Object> warning = new LinkedHashMap<>();
        warning.put("rowNo", rowNo);
        warning.put("code", code);
        warning.put("field", field.key());
        warning.put("header", field.header());
        return warning;
    }

    private record Normalized(Object value, List<String> warnings, Map<String,Object> issue) {}

    private Normalized normalize(CrmCatalog.Field field, String raw, String hint, int rowNo, String cell) {
        List<String> warnings = new ArrayList<>();
        try {
            return switch (field.type()) {
                case "text" -> new Normalized(raw.strip(), warnings, null);
                case "identifier" -> {
                    String value = raw.strip();
                    if ("number".equals(hint)) {
                        warnings.add("IDENTIFIER_NUMERIC");
                        if (value.contains("E") || value.contains("e")) warnings.add("IDENTIFIER_PRECISION_LOST");
                    }
                    yield new Normalized(value, warnings, null);
                }
                case "integer" -> {
                    String cleaned = raw.replace(",", "").replace(" ", "").strip();
                    if (!cleaned.matches("-?\\d+")) throw new NumberFormatException();
                    BigInteger value = new BigInteger(cleaned);
                    if (value.bitLength() > 31) throw new NumberFormatException();
                    yield new Normalized(value.intValue(), warnings, null);
                }
                case "decimal" -> {
                    String cleaned = raw.replace("¥", "").replace("￥", "").replace(",", "")
                            .replace("元", "").replace(" ", "").strip();
                    BigDecimal value = new BigDecimal(cleaned);
                    if (value.stripTrailingZeros().scale() > 2) throw new NumberFormatException();
                    yield new Normalized(value.setScale(2, RoundingMode.UNNECESSARY).toPlainString(), warnings, null);
                }
                case "date" -> new Normalized(date(raw).toString(), warnings, null);
                case "datetime" -> new Normalized(dateTime(raw).toString(), warnings, null);
                default -> new Normalized(raw.strip(), warnings, null);
            };
        } catch (NumberFormatException | DateTimeParseException | ArithmeticException error) {
            return new Normalized(null, warnings, issue(rowNo, "INVALID_VALUE",
                    field.header() + "格式不正确：" + raw, field.key(), field.header(), cell));
        }
    }

    private static LocalDate date(String raw) {
        String text = raw.strip();
        for (String pattern : List.of("yyyy-MM-dd", "yyyy-M-d", "yyyy/M/d", "yyyy.M.d", "yyyy年M月d日",
                "M/d/yyyy", "M/d/yy", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss")) {
            try {
                if (pattern.contains("H")) return LocalDateTime.parse(text, DateTimeFormatter.ofPattern(pattern)).toLocalDate();
                return LocalDate.parse(text, DateTimeFormatter.ofPattern(pattern));
            } catch (DateTimeParseException ignored) {
            }
        }
        throw new DateTimeParseException("invalid date", text, 0);
    }

    private static LocalDateTime dateTime(String raw) {
        String text = raw.strip();
        for (String pattern : List.of("yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss",
                "yyyy-MM-dd HH:mm", "yyyy/M/d H:mm:ss", "yyyy/M/d H:mm", "yyyy-M-d H:mm:ss", "yyyy-M-d H:mm")) {
            try {
                return LocalDateTime.parse(text, DateTimeFormatter.ofPattern(pattern));
            } catch (DateTimeParseException ignored) {
            }
        }
        try {
            return date(text).atStartOfDay();
        } catch (DateTimeParseException error) {
            throw new DateTimeParseException("invalid datetime", text, 0);
        }
    }

    private static String rawValue(CrmCatalog.Field field, CrmExcelReader.CellValue cell) {
        if (cell.kind() == CrmExcelReader.Kind.DATE) {
            if (cell.date() != null) return cell.date().toString();
            if (cell.dateTime() != null) return cell.dateTime().toString();
        }
        if (cell.kind() == CrmExcelReader.Kind.NUMBER) {
            if (("identifier".equals(field.type()) || "text".equals(field.type()))
                    && cell.format() != null && "General".equalsIgnoreCase(cell.format())) {
                double value = cell.number();
                if (value == Math.rint(value) && Math.abs(value) < 1e18)
                    return BigInteger.valueOf((long) value).toString();
            }
            return cell.display();
        }
        return cell.text();
    }

    private static String kindHint(CrmExcelReader.CellValue cell) {
        return switch (cell.kind()) {
            case DATE -> "date";
            case NUMBER -> "number";
            default -> "text";
        };
    }

    private static String cell(CrmCatalog.Field field, int rowNo, Map<String,Integer> indexByField) {
        Integer index = field == null ? null : indexByField.get(field.key());
        if (index == null) return null;
        return CrmExcelReader.column(index + 1) + rowNo;
    }

    private static String cell(CrmCatalog.Field field, int rowNo) {
        return field == null ? null : CrmExcelReader.column(1) + rowNo;
    }

    // ---- Customer/alias lookup and value comparisons.

    private List<Map<String,Object>> customersByName(String organizationId, String name) {
        return db.list("SELECT id,kind,name,phone,email FROM customers WHERE organization_id=? AND BINARY name=? ORDER BY id",
                organizationId, name);
    }

    private String aliasCustomer(String organizationId, String sourceKey, String sourceName) {
        var row = db.find("SELECT customer_id FROM crm_source_customer_aliases WHERE organization_id=? "
                + "AND source_key=? AND BINARY source_name=?", organizationId, sourceKey, sourceName);
        return row == null ? null : s(row, "customerId");
    }

    private Map<String,Object> lookupCandidate(String organizationId, String id) {
        return db.find("SELECT id,kind,name,phone,email FROM customers WHERE organization_id=? AND id=?",
                organizationId, id);
    }

    private boolean offeredOwner(String organizationId, String sourceKey, Map<String,Object> preview,
                                 Map<String,Object> row, String customerId) {
        boolean offered = maps(preview.get("issues")).stream().anyMatch(issue ->
                "SOURCE_OWNERSHIP_CONFLICT".equals(issue.get("code")) &&
                intOf(issue.get("rowNo")) == n(row, "rowNo") &&
                maps(issue.get("details")).stream().anyMatch(candidate -> customerId.equals(s(candidate, "id"))));
        if (!offered) return false;
        String key = s(row, "detailKey");
        return maps(preview.get("details")).stream().anyMatch(detail ->
                Objects.equals(key, detail.get("detailKey")) &&
                maps(detail.get("owners")).equals(recordOwners(organizationId, sourceKey, key)));
    }

    private List<Map<String,Object>> recordOwners(String organizationId, String sourceKey, String detailKey) {
        return db.list("SELECT d.id,c.customer_id,c.id AS card_id,u.name,"
                        + "CAST(d.row_version AS CHAR) AS detail_version,CAST(c.row_version AS CHAR) AS card_version "
                        + "FROM customer_source_details d JOIN customer_source_cards c "
                        + "ON c.organization_id=d.organization_id AND c.id=d.card_id "
                        + "JOIN customers u ON u.organization_id=c.organization_id AND u.id=c.customer_id "
                        + "WHERE d.organization_id=? AND c.source_key=? AND d.detail_key=? "
                        + "AND d.deleted_at IS NULL ORDER BY d.id", organizationId, sourceKey, detailKey);
    }

    private Map<String,Object> customerMatch(String organizationId, String sourceKey, String name,
                                             List<Map<String,Object>> exact) {
        String alias = aliasCustomer(organizationId, sourceKey, name);
        Map<String,Object> candidates = new LinkedHashMap<>();
        for (var row : exact) candidates.put(s(row, "id"), s(row, "name"));
        if (alias != null && !candidates.containsKey(alias)) {
            var row = lookupCandidate(organizationId, alias);
            if (row != null) candidates.put(alias, s(row, "name"));
        }
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("alias", alias);
        result.put("exact", exact.stream().map(row -> s(row, "id")).toList());
        result.put("candidates", candidates);
        return result;
    }

    private Map<String,Object> candidate(Map<String,Object> customer) {
        Map<String,Object> item = new LinkedHashMap<>();
        item.put("id", s(customer, "id"));
        item.put("name", s(customer, "name"));
        item.put("kind", s(customer, "kind"));
        item.put("phone", s(customer, "phone"));
        item.put("email", s(customer, "email"));
        return item;
    }

    private static boolean sameValue(CrmCatalog.Field field, Object left, Object right) {
        if (left == null || (left instanceof String text && text.isBlank())) left = null;
        if (right == null || (right instanceof String text && text.isBlank())) right = null;
        if (left == null || right == null) return left == right;
        if (field != null && Set.of("decimal", "integer").contains(field.type())) {
            try {
                return new BigDecimal(left.toString()).compareTo(new BigDecimal(right.toString())) == 0;
            } catch (NumberFormatException ignored) {
            }
        }
        return left.toString().equals(right.toString());
    }

    private static Map<String,Object> merge(Map<String,Object> base, Map<String,Object> changes) {
        Map<String,Object> result = new LinkedHashMap<>(base == null ? Map.of() : base);
        if (changes == null) return result;
        for (var entry : changes.entrySet()) {
            if (entry.getValue() == null) result.remove(entry.getKey());
            else result.put(entry.getKey(), entry.getValue());
        }
        return result;
    }

    private static List<Object> distinct(List<Map<String,Object>> rows, String key) {
        List<Object> values = new ArrayList<>();
        for (Map<String,Object> row : rows) {
            Object value = map(row.get("values")).get(key);
            if (value == null || value.toString().isBlank()) continue;
            boolean seen = values.stream().anyMatch(existing -> existing.toString().equals(value.toString()));
            if (!seen) values.add(value);
        }
        return values;
    }

    private static List<Integer> rowsWith(List<Map<String,Object>> rows, String key) {
        List<Integer> result = new ArrayList<>();
        for (Map<String,Object> row : rows)
            if (map(row.get("values")).get(key) != null) result.add((int) n(row, "rowNo"));
        return result;
    }

    private static List<Integer> rowsOf(List<Map<String,Object>> rows) {
        return rows.stream().map(row -> (int) n(row, "rowNo")).toList();
    }

    private static int firstRow(List<Map<String,Object>> rows) {
        return rows.isEmpty() ? 0 : (int) n(rows.getFirst(), "rowNo");
    }

    private static CrmCatalog.Field field(List<CrmCatalog.Field> fields, String key) {
        return fields.stream().filter(field -> field.key().equals(key)).findFirst().orElse(null);
    }

    private List<CrmCatalog.Field> orderedFields(List<CrmCatalog.Field> fields) {
        List<CrmCatalog.Field> result = new ArrayList<>(fields.stream()
                .filter(CrmCatalog.Field::active).filter(CrmCatalog.Field::importColumn)
                .sorted(java.util.Comparator.comparing(CrmCatalog.Field::section).reversed()
                        .thenComparingInt(CrmCatalog.Field::displayOrder)
                        .thenComparing(CrmCatalog.Field::key))
                .toList());
        CrmCatalog.Field matching = result.stream().filter(CrmCatalog.Field::matchingKey).findFirst().orElse(null);
        if (matching != null && result.size() > 1) {
            result.remove(matching);
            result.add(1, matching);
        }
        return result;
    }

    private Map<String,Integer> templatePositions(List<CrmCatalog.Field> fields) {
        Map<String,Integer> positions = new LinkedHashMap<>();
        List<CrmCatalog.Field> ordered = orderedFields(fields);
        for (int i = 0; i < ordered.size(); i++) positions.put(ordered.get(i).key(), i);
        return positions;
    }

    private static Map<String,Object> displayMap(List<CrmCatalog.Field> fields, String section,
                                                 Map<String,Object> values) {
        Map<String,Object> result = new LinkedHashMap<>();
        for (CrmCatalog.Field field : fields) {
            if (!section.equals(field.section())) continue;
            if (values == null || !values.containsKey(field.key())) continue;
            result.put(field.key(), values.get(field.key()));
        }
        return result;
    }

    private static List<Map<String,Object>> diff(List<CrmCatalog.Field> fields, String section,
                                                 Map<String,Object> before, Map<String,Object> after) {
        List<Map<String,Object>> result = new ArrayList<>();
        for (CrmCatalog.Field field : fields) {
            if (!section.equals(field.section())) continue;
            Object left = before == null ? null : before.get(field.key());
            Object right = after == null ? null : after.get(field.key());
            if (sameValue(field, left, right)) continue;
            Map<String,Object> change = new LinkedHashMap<>();
            change.put("field", field.key());
            change.put("label", field.header());
            change.put("before", left);
            change.put("after", right);
            result.add(change);
        }
        return result;
    }

    private CrmCatalog.Source requireSource(String sourceKey) {
        CrmCatalog.Source source = catalog.source(sourceKey);
        if (source == null) throw new ApiException(404, "SOURCE_NOT_FOUND", "信息源不存在或已停用");
        return source;
    }

    // ---- Small parsing helpers.

    private static Map<String,Object> map(Object value) {
        if (value instanceof Map<?,?> raw) {
            Map<String,Object> result = new LinkedHashMap<>();
            raw.forEach((key, item) -> result.put(String.valueOf(key), item));
            return result;
        }
        return new LinkedHashMap<>();
    }

    private static List<?> list(Object value) {
        return value instanceof List<?> items ? items : List.of();
    }

    @SuppressWarnings("unchecked")
    private static List<Map<String,Object>> maps(Object value) {
        if (!(value instanceof List<?> list)) return List.of();
        List<Map<String,Object>> result = new ArrayList<>();
        for (Object item : list) if (item instanceof Map<?,?>) result.add(map(item));
        return result;
    }

    private static String str(Object value) {
        return value == null ? null : value.toString();
    }

    private static long longOf(Object value) {
        if (value instanceof Number number) return number.longValue();
        return value == null ? 0 : Long.parseLong(value.toString());
    }

    private static int intOf(Object value) {
        if (value instanceof Number number) return number.intValue();
        return value == null ? 0 : Integer.parseInt(value.toString());
    }

    private static Integer intOrNull(Object value) {
        if (value == null) return null;
        if (value instanceof Number number) return number.intValue();
        try {
            return Integer.parseInt(value.toString().strip());
        } catch (NumberFormatException error) {
            return null;
        }
    }

    private static boolean boolOf(Object value) {
        if (value instanceof Boolean flag) return flag;
        if (value instanceof Number number) return number.intValue() != 0;
        return value != null && Boolean.parseBoolean(value.toString());
    }

    private static void allowed(Map<String,Object> input, Set<String> keys) {
        if (!keys.containsAll(input.keySet())) throw new ApiException(400, "INVALID_INPUT", "请求含不支持的字段");
    }

    private static int limit(String raw) {
        if (raw == null || raw.isBlank()) return 20;
        try {
            return Math.max(1, Math.min(100, Integer.parseInt(raw.strip())));
        } catch (NumberFormatException error) {
            throw new ApiException(400, "INVALID_INPUT", "分页大小无效");
        }
    }

    private static int offset(String raw) {
        if (raw == null || raw.isBlank()) return 0;
        try {
            return Math.max(0, Integer.parseInt(raw.strip()));
        } catch (NumberFormatException error) {
            throw new ApiException(400, "INVALID_INPUT", "分页位置无效");
        }
    }

    private static String cleanFileName(String raw) {
        if (raw == null) return "工作簿.xlsx";
        String name = raw.replace('\\', '/');
        name = name.substring(name.lastIndexOf('/') + 1).replaceAll("[\\r\\n\\t]", "").strip();
        if (name.isEmpty()) name = "工作簿.xlsx";
        return name.length() > 255 ? name.substring(0, 255) : name;
    }

    public static String sha256(byte[] content) {
        if (content == null) return null;
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(content));
        } catch (NoSuchAlgorithmException error) {
            throw new IllegalStateException(error);
        }
    }

    private static ApiException stale(String message) {
        return new ApiException(409, "IMPORT_PREVIEW_STALE", message);
    }

    private record PlanResult(Map<String,Object> plan, Map<String,Object> preview,
                              Map<Integer,Map<String,Object>> rowStates, int blocking) {}
}
