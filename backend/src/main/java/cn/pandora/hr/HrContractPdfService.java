package cn.pandora.hr;

import cn.pandora.common.ApiException;
import org.apache.pdfbox.Loader;
import org.apache.pdfbox.pdmodel.PDDocument;
import org.apache.pdfbox.pdmodel.interactive.form.PDAcroForm;
import org.apache.pdfbox.pdmodel.interactive.form.PDField;
import org.apache.poi.xwpf.usermodel.IBodyElement;
import org.apache.poi.xwpf.usermodel.XWPFDocument;
import org.apache.poi.xwpf.usermodel.XWPFParagraph;
import org.apache.poi.xwpf.usermodel.XWPFTable;
import org.apache.poi.xwpf.usermodel.XWPFTableCell;
import org.apache.poi.xwpf.usermodel.XWPFTableRow;
import org.springframework.core.io.ClassPathResource;
import org.springframework.stereotype.Service;
import org.springframework.web.multipart.MultipartFile;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.security.MessageDigest;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;

/**
 * Versioned labor-contract document service.
 *
 * DOCX is the default editable template and recognition format. The legacy AcroForm PDF reader is
 * retained so existing signed PDFs remain downloadable and old onboarding flows keep working.
 * The service reads document text only; it never executes macros, embedded files, JavaScript or
 * external references, and preview input is never persisted.
 */
@Service
public class HrContractPdfService {
    public static final int MAX_PDF_BYTES = 10 * 1024 * 1024;
    public static final int MAX_FILE_BYTES = MAX_PDF_BYTES;
    public static final String PDF_MEDIA_TYPE = "application/pdf";
    public static final String DOCX_MEDIA_TYPE =
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document";

    public static final List<String> BASE_FIELDS = List.of(
            "employeeName", "idCardNo", "loginPhone", "actualHireDate",
            "contractCode", "termType", "contractStartDate", "contractEndDate");
    public static final List<String> SUPPLEMENT_FIELDS = List.of(
            "workContent", "workLocation", "probationPeriod", "probationSalary",
            "regularSalary", "salaryStructure", "payDay", "workingHours",
            "leaveArrangement", "socialInsurance", "benefits", "laborProtection",
            "otherTerms", "signingDate");
    public static final List<String> FIELDS;
    public static final Map<String, String> LABELS;

    static {
        List<String> all = new ArrayList<>(BASE_FIELDS);
        all.addAll(SUPPLEMENT_FIELDS);
        FIELDS = List.copyOf(all);
        Map<String, String> labels = new LinkedHashMap<>();
        labels.put("employeeName", "姓名");
        labels.put("idCardNo", "身份证号");
        labels.put("loginPhone", "登录手机号");
        labels.put("actualHireDate", "实际入职日期");
        labels.put("contractCode", "合同编号");
        labels.put("termType", "合同期限类型");
        labels.put("contractStartDate", "合同开始日");
        labels.put("contractEndDate", "合同截止日");
        labels.put("workContent", "工作内容");
        labels.put("workLocation", "工作地点");
        labels.put("probationPeriod", "试用期");
        labels.put("probationSalary", "试用期工资");
        labels.put("regularSalary", "正式工资");
        labels.put("salaryStructure", "工资构成");
        labels.put("payDay", "发薪日期");
        labels.put("workingHours", "工时制度");
        labels.put("leaveArrangement", "休息休假");
        labels.put("socialInsurance", "社会保险");
        labels.put("benefits", "福利待遇");
        labels.put("laborProtection", "劳动保护");
        labels.put("otherTerms", "其他约定");
        labels.put("signingDate", "签署日期");
        LABELS = Collections.unmodifiableMap(labels);
    }

    private static final String TEMPLATE_RESOURCE = "hr/labor-contract-v2.docx";
    private static final String LEGACY_PDF_RESOURCE = "hr/labor-contract-v1.pdf";
    private static final int MAX_DOCX_ENTRIES = 512;
    private static final long MAX_DOCX_UNCOMPRESSED_BYTES = 50L * 1024 * 1024;
    private static final Pattern DATE_PATTERN = Pattern.compile(
            "^(\\d{4})\\s*[-/.年]\\s*(\\d{1,2})\\s*[-/.月]\\s*(\\d{1,2})\\s*日?$");
    private static final Map<String, String> ALIASES = aliases();
    private static final Set<String> DATE_FIELDS = Set.of(
            "actualHireDate", "contractStartDate", "contractEndDate", "signingDate");

    public byte[] template() {
        return resource(TEMPLATE_RESOURCE, "合同模板尚未安装", "无法读取合同模板");
    }

    /** Legacy PDF remains available for tests and for callers that explicitly need the old format. */
    public byte[] templatePdf() {
        return resource(LEGACY_PDF_RESOURCE, "旧版合同模板尚未安装", "无法读取旧版合同模板");
    }

    public String templateVersion() {
        return "v2";
    }

    public String templateFileName() {
        return "labor-contract-" + templateVersion() + ".docx";
    }

    private static byte[] resource(String path, String missing, String unavailable) {
        ClassPathResource resource = new ClassPathResource(path);
        if (!resource.exists()) throw new ApiException(500, "TEMPLATE_MISSING", missing);
        try (InputStream input = resource.getInputStream()) {
            return input.readAllBytes();
        } catch (IOException error) {
            throw new ApiException(500, "TEMPLATE_UNAVAILABLE", unavailable);
        }
    }

    public Parsed parse(MultipartFile file) {
        if (file == null || file.isEmpty()) throw invalid("请选择劳动合同 DOCX 或 PDF");
        if (file.getSize() <= 0 || file.getSize() > MAX_FILE_BYTES) {
            throw invalid("劳动合同须为10 MiB以内的 DOCX 或 PDF");
        }
        byte[] content;
        try {
            content = file.getBytes();
        } catch (IOException error) {
            throw invalid("无法读取上传文件");
        }
        return parse(content, Objects.toString(file.getOriginalFilename(), ""));
    }

    public Parsed parse(byte[] content, String originalName) {
        if (content == null || content.length == 0) throw invalid("请选择劳动合同 DOCX 或 PDF");
        if (content.length > MAX_FILE_BYTES) throw invalid("劳动合同须为10 MiB以内的 DOCX 或 PDF");
        String fileName = sanitizeName(originalName);
        if (isPdf(content)) return parsePdf(content, fileName);
        if (isZip(content)) return parseDocx(content, fileName);
        throw invalid("劳动合同必须是真正的 DOCX 或 PDF 文件");
    }

    private Parsed parsePdf(byte[] content, String fileName) {
        Map<String, String> fields = emptyFields();
        try (PDDocument document = Loader.loadPDF(content)) {
            if (document.isEncrypted()) throw invalid("劳动合同 PDF 不能加密");
            if (document.getDocumentCatalog().getOpenAction() != null) {
                throw invalid("劳动合同 PDF 不能包含自动执行动作");
            }
            PDAcroForm form = document.getDocumentCatalog().getAcroForm();
            if (form != null) {
                for (String name : BASE_FIELDS) {
                    PDField field = form.getField(name);
                    fields.put(name, field == null ? "" : cleanValue(field.getValueAsString()));
                }
            }
        } catch (ApiException error) {
            throw error;
        } catch (IOException | RuntimeException error) {
            throw invalid("劳动合同 PDF 损坏或无法读取");
        }
        normalizeFields(fields);
        return new Parsed(fileName, content.length, sha256(content), fields, content, PDF_MEDIA_TYPE);
    }

    private Parsed parseDocx(byte[] content, String fileName) {
        validateDocxPackage(content);
        Map<String, String> fields = emptyFields();
        try (XWPFDocument document = new XWPFDocument(new ByteArrayInputStream(content))) {
            for (IBodyElement element : document.getBodyElements()) {
                if (element instanceof XWPFParagraph paragraph) {
                    parseLine(paragraph.getText(), fields);
                } else if (element instanceof XWPFTable table) {
                    parseTable(table, fields);
                }
            }
        } catch (ApiException error) {
            throw error;
        } catch (IOException | RuntimeException error) {
            throw invalid("劳动合同 DOCX 损坏或无法读取");
        }
        normalizeFields(fields);
        return new Parsed(fileName, content.length, sha256(content), fields, content, DOCX_MEDIA_TYPE);
    }

    private static void parseTable(XWPFTable table, Map<String, String> fields) {
        for (XWPFTableRow row : table.getRows()) {
            List<XWPFTableCell> cells = row.getTableCells();
            if (cells.size() < 2) continue;
            String key = labelKey(cells.get(0).getText());
            if (key == null) continue;
            String value = cleanValue(cells.get(1).getText());
            if (!value.isEmpty()) fields.put(key, value);
        }
    }

    private static void parseLine(String raw, Map<String, String> fields) {
        if (raw == null) return;
        String line = raw.strip();
        if (line.isEmpty()) return;
        int full = line.lastIndexOf('：');
        int ascii = line.lastIndexOf(':');
        int index = Math.max(full, ascii);
        if (index <= 0) return;
        String key = labelKey(line.substring(0, index));
        if (key == null) return;
        String value = cleanValue(line.substring(index + 1));
        if (!value.isEmpty()) fields.put(key, value);
    }

    private static String labelKey(String rawLabel) {
        String label = cleanLabel(rawLabel);
        if (label.isEmpty()) return null;
        String direct = ALIASES.get(label);
        if (direct != null) return direct;
        // A table label may carry its formatting hint in parentheses, e.g. 合同期限类型（固定期限/无固定期限）.
        String withoutHint = label.replaceAll("[（(].*?[）)]", "").strip();
        return ALIASES.get(withoutHint);
    }

    private static String cleanLabel(String value) {
        String text = Objects.toString(value, "").strip();
        text = text.replaceAll("^[0-9一二三四五六七八九十]+[、.．\\s]+", "");
        text = text.replaceAll("[：:]$", "").strip();
        return text.replaceAll("\\s+", "");
    }

    private static Map<String, String> aliases() {
        Map<String, String> aliases = new LinkedHashMap<>();
        aliases.put("员工姓名", "employeeName");
        aliases.put("姓名", "employeeName");
        aliases.put("身份证号", "idCardNo");
        aliases.put("身份证号码", "idCardNo");
        aliases.put("登录手机号", "loginPhone");
        aliases.put("手机号", "loginPhone");
        aliases.put("实际入职日期", "actualHireDate");
        aliases.put("实际入职日", "actualHireDate");
        aliases.put("合同编号", "contractCode");
        aliases.put("合同标识", "contractCode");
        aliases.put("合同期限类型", "termType");
        aliases.put("合同期限", "termType");
        aliases.put("合同开始日", "contractStartDate");
        aliases.put("合同开始日期", "contractStartDate");
        aliases.put("合同截止日", "contractEndDate");
        aliases.put("合同截止日期", "contractEndDate");
        aliases.put("合同结束日", "contractEndDate");
        aliases.put("工作内容", "workContent");
        aliases.put("工作职责", "workContent");
        aliases.put("工作地点", "workLocation");
        aliases.put("试用期", "probationPeriod");
        aliases.put("试用期期限", "probationPeriod");
        aliases.put("试用期工资", "probationSalary");
        aliases.put("正式工资", "regularSalary");
        aliases.put("转正工资", "regularSalary");
        aliases.put("工资构成", "salaryStructure");
        aliases.put("薪酬构成", "salaryStructure");
        aliases.put("发薪日期", "payDay");
        aliases.put("发薪日", "payDay");
        aliases.put("工资发放日", "payDay");
        aliases.put("工时制度", "workingHours");
        aliases.put("工作时间", "workingHours");
        aliases.put("休息休假", "leaveArrangement");
        aliases.put("休假安排", "leaveArrangement");
        aliases.put("社会保险", "socialInsurance");
        aliases.put("社会保险及福利", "socialInsurance");
        aliases.put("福利待遇", "benefits");
        aliases.put("劳动保护", "laborProtection");
        aliases.put("其他约定", "otherTerms");
        aliases.put("其他条款", "otherTerms");
        aliases.put("签署日期", "signingDate");
        aliases.put("签订日期", "signingDate");
        return Collections.unmodifiableMap(aliases);
    }

    private static Map<String, String> emptyFields() {
        Map<String, String> fields = new LinkedHashMap<>();
        for (String field : FIELDS) fields.put(field, "");
        return fields;
    }

    private static void normalizeFields(Map<String, String> fields) {
        for (String field : DATE_FIELDS) {
            String value = fields.get(field);
            if (value != null && !value.isBlank()) fields.put(field, normalizeDate(value));
        }
    }

    private static String normalizeDate(String raw) {
        String value = raw.strip();
        Matcher matcher = DATE_PATTERN.matcher(value);
        if (!matcher.matches()) return value;
        try {
            return LocalDate.of(Integer.parseInt(matcher.group(1)), Integer.parseInt(matcher.group(2)),
                    Integer.parseInt(matcher.group(3))).format(DateTimeFormatter.ISO_LOCAL_DATE);
        } catch (NumberFormatException | DateTimeParseException error) {
            return value;
        }
    }

    private static String cleanValue(String raw) {
        String value = Objects.toString(raw, "").strip();
        if (value.matches("^[_\\-—\\s]+$")) return "";
        if (value.matches("^[（(]?\\s*请填写\\s*[）)]?$")) return "";
        return value;
    }

    private static boolean isPdf(byte[] content) {
        return content.length >= 5 && content[0] == '%' && content[1] == 'P'
                && content[2] == 'D' && content[3] == 'F' && content[4] == '-';
    }

    private static boolean isZip(byte[] content) {
        return content.length >= 4 && content[0] == 'P' && content[1] == 'K'
                && (content[2] == 3 || content[2] == 5 || content[2] == 7);
    }

    private static void validateDocxPackage(byte[] content) {
        boolean document = false;
        boolean contentTypes = false;
        int entries = 0;
        long total = 0;
        try (ZipInputStream zip = new ZipInputStream(new ByteArrayInputStream(content))) {
            ZipEntry entry;
            byte[] buffer = new byte[8192];
            while ((entry = zip.getNextEntry()) != null) {
                if (++entries > MAX_DOCX_ENTRIES) throw invalid("劳动合同 DOCX 文件结构过大");
                String name = entry.getName().replace('\\', '/');
                if (name.isBlank() || name.startsWith("/") || name.contains("../")
                        || name.contains("/../")) {
                    throw invalid("劳动合同 DOCX 文件路径无效");
                }
                String lower = name.toLowerCase(Locale.ROOT);
                if (lower.contains("vbaproject") || lower.contains("externallinks")
                        || lower.contains("/embeddings/") || lower.contains("activex")) {
                    throw invalid("劳动合同 DOCX 不能包含宏、外部引用或嵌入对象");
                }
                if (lower.equals("word/document.xml")) document = true;
                if (lower.equals("[content_types].xml")) contentTypes = true;
                ByteArrayOutputStream item = new ByteArrayOutputStream();
                int read;
                while ((read = zip.read(buffer)) != -1) {
                    total += read;
                    if (total > MAX_DOCX_UNCOMPRESSED_BYTES) {
                        throw invalid("劳动合同 DOCX 解压后过大");
                    }
                    item.write(buffer, 0, read);
                }
                String text = item.toString(java.nio.charset.StandardCharsets.UTF_8);
                if (lower.endsWith(".rels") && (text.contains("TargetMode=\"External\"")
                        || text.contains("TargetMode='External'"))) {
                    throw invalid("劳动合同 DOCX 不能包含外部引用");
                }
                if (lower.endsWith(".xml") && (text.contains("w:externalReference")
                        || text.contains("w:altChunk"))) {
                    throw invalid("劳动合同 DOCX 不能包含外部引用");
                }
                if (lower.endsWith("vbaProject.bin")) {
                    throw invalid("劳动合同 DOCX 不能包含宏");
                }
            }
        } catch (ApiException error) {
            throw error;
        } catch (IOException | RuntimeException error) {
            throw invalid("劳动合同 DOCX 是损坏或无效的压缩文档");
        }
        if (!document || !contentTypes) throw invalid("劳动合同必须是 Word DOCX 文档，不能是普通压缩包");
    }

    public void requireMatching(Parsed parsed, Map<String, Object> payload) {
        compare(parsed, payload, "employeeName", "employeeName", "姓名");
        compare(parsed, payload, "idCardNo", "idCardNo", "身份证号");
        compare(parsed, payload, "loginPhone", "loginPhone", "登录手机号");
        compare(parsed, payload, "actualHireDate", "hireDate", "实际入职日");
        compare(parsed, payload, "contractCode", "contractCode", "合同编号");
        compare(parsed, payload, "contractStartDate", "startDate", "合同开始日");
        compare(parsed, payload, "contractEndDate", "endDate", "合同截止日");
        for (String field : SUPPLEMENT_FIELDS) {
            compare(parsed, payload, field, field, LABELS.get(field));
        }
        String templateTerm = parsed.fields().get("termType");
        if (!templateTerm.isBlank()) {
            String expected = payload.get("endDate") == null ? "open" : "fixed";
            String actual = normalizeTerm(templateTerm);
            if (!actual.isEmpty() && !actual.equals(expected)) {
                throw new ApiException(409, "CONTRACT_FIELD_MISMATCH", "合同期限类型与表单不一致");
            }
        }
    }

    private static void compare(Parsed parsed, Map<String, Object> payload, String field, String key, String label) {
        String recognized = normalizeForMatch(field, parsed.fields().get(field));
        if (recognized.isEmpty() || !payload.containsKey(key)) return;
        String submitted = normalizeForMatch(field, payload.get(key));
        if (!recognized.equals(submitted)) {
            throw new ApiException(409, "CONTRACT_FIELD_MISMATCH",
                    "合同中的" + label + "与本次办理资料不一致，请重新核对");
        }
    }

    private static String normalizeForMatch(String field, Object value) {
        String text = normalize(value).replaceAll("\\s+", " ");
        if (DATE_FIELDS.contains(field) && !text.isEmpty()) return normalizeDate(text);
        if ("termType".equals(field)) return normalizeTerm(text);
        return text;
    }

    private static String normalizeTerm(String value) {
        String text = normalize(value).toLowerCase(Locale.ROOT);
        if (text.equals("固定期限") || text.equals("fixed") || text.equals("fixed_term")
                || text.equals("固定")) return "fixed";
        if (text.equals("无固定期限") || text.equals("open") || text.equals("open_ended")
                || text.equals("无固定")) return "open";
        return "";
    }

    private static String normalize(String value) {
        return value == null ? "" : value.strip();
    }

    private static String normalize(Object value) {
        return value == null ? "" : cleanValue(String.valueOf(value));
    }

    private static String sanitizeName(String name) {
        String text = Objects.toString(name, "").replace('\\', '/');
        text = text.substring(text.lastIndexOf('/') + 1).strip();
        if (text.isBlank() || text.length() > 255) throw invalid("文件名无效");
        return text;
    }

    private static String sha256(byte[] content) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(content));
        } catch (Exception error) {
            throw new IllegalStateException("无法计算文件摘要", error);
        }
    }

    private static ApiException invalid(String message) {
        return new ApiException(400, "INVALID_CONTRACT_FILE", message);
    }

    public record Parsed(String fileName, int byteSize, String sha256, Map<String, String> fields,
                         byte[] content, String mediaType) {
        public Parsed {
            fields = Collections.unmodifiableMap(new LinkedHashMap<>(fields));
            content = content.clone();
        }

        public Parsed(String fileName, int byteSize, String sha256, Map<String, String> fields, byte[] content) {
            this(fileName, byteSize, sha256, fields, content, DOCX_MEDIA_TYPE);
        }
    }
}
