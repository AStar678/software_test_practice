package cn.pandora.hr;

import cn.pandora.common.ApiException;
import org.apache.pdfbox.Loader;
import org.apache.pdfbox.pdmodel.PDDocument;
import org.apache.pdfbox.pdmodel.interactive.form.PDAcroForm;
import org.apache.pdfbox.pdmodel.interactive.form.PDField;
import org.springframework.core.io.ClassPathResource;
import org.springframework.stereotype.Service;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.io.InputStream;
import java.security.MessageDigest;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Versioned labor-contract PDF and its AcroForm field reader.
 *
 * The service only reads document structure and form values. It never executes JavaScript, launch
 * actions, embedded files or external references, and it does not persist preview input.
 */
@Service
public class HrContractPdfService {
    public static final int MAX_PDF_BYTES = 10 * 1024 * 1024;
    public static final List<String> FIELDS = List.of(
            "employeeName", "idCardNo", "loginPhone", "actualHireDate",
            "contractCode", "termType", "contractStartDate", "contractEndDate");

    private static final String TEMPLATE_RESOURCE = "hr/labor-contract-v1.pdf";

    public byte[] template() {
        ClassPathResource resource = new ClassPathResource(TEMPLATE_RESOURCE);
        if (!resource.exists()) throw new ApiException(500, "TEMPLATE_MISSING", "合同模板尚未安装");
        try (InputStream input = resource.getInputStream()) {
            return input.readAllBytes();
        } catch (IOException error) {
            throw new ApiException(500, "TEMPLATE_UNAVAILABLE", "无法读取合同模板");
        }
    }

    public String templateVersion() {
        return "v1";
    }

    public Parsed parse(MultipartFile file) {
        if (file == null || file.isEmpty()) throw invalid("请选择劳动合同 PDF");
        if (file.getSize() <= 0 || file.getSize() > MAX_PDF_BYTES) throw invalid("劳动合同须为10 MiB以内的PDF");
        byte[] content;
        try {
            content = file.getBytes();
        } catch (IOException error) {
            throw invalid("无法读取上传文件");
        }
        return parse(content, Objects.toString(file.getOriginalFilename(), ""));
    }

    public Parsed parse(byte[] content, String originalName) {
        if (content == null || content.length == 0) throw invalid("请选择劳动合同 PDF");
        if (content.length > MAX_PDF_BYTES) throw invalid("劳动合同须为10 MiB以内的PDF");
        if (content.length < 5 || content[0] != '%' || content[1] != 'P'
                || content[2] != 'D' || content[3] != 'F' || content[4] != '-') {
            throw invalid("劳动合同必须是真正的 PDF 文件");
        }
        String fileName = sanitizeName(originalName);
        Map<String, String> fields = new LinkedHashMap<>();
        try (PDDocument document = Loader.loadPDF(content)) {
            if (document.isEncrypted()) throw invalid("劳动合同 PDF 不能加密");
            if (document.getDocumentCatalog().getOpenAction() != null)
                throw invalid("劳动合同 PDF 不能包含自动执行动作");
            PDAcroForm form = document.getDocumentCatalog().getAcroForm();
            if (form != null) {
                for (String name : FIELDS) {
                    PDField field = form.getField(name);
                    fields.put(name, field == null ? "" : normalize(field.getValueAsString()));
                }
            } else {
                for (String name : FIELDS) fields.put(name, "");
            }
        } catch (ApiException error) {
            throw error;
        } catch (IOException | RuntimeException error) {
            throw invalid("劳动合同 PDF 损坏或无法读取");
        }
        return new Parsed(fileName, content.length, sha256(content), fields, content);
    }

    public void requireMatching(Parsed parsed, Map<String, Object> payload) {
        compare(parsed, payload, "employeeName", "employeeName", "姓名");
        compare(parsed, payload, "idCardNo", "idCardNo", "身份证号");
        compare(parsed, payload, "loginPhone", "loginPhone", "登录手机号");
        compare(parsed, payload, "actualHireDate", "hireDate", "实际入职日");
        compare(parsed, payload, "contractCode", "contractCode", "合同编号");
        compare(parsed, payload, "contractStartDate", "startDate", "合同开始日");
        compare(parsed, payload, "contractEndDate", "endDate", "合同截止日");
        String templateTerm = parsed.fields().get("termType");
        if (!templateTerm.isBlank()) {
            String expected = payload.get("endDate") == null ? "open" : "fixed";
            String actual = normalizeTerm(templateTerm);
            if (!actual.isEmpty() && !actual.equals(expected))
                throw new ApiException(409, "CONTRACT_FIELD_MISMATCH", "合同期限类型与表单不一致");
        }
    }

    private static void compare(Parsed parsed, Map<String, Object> payload, String field, String key, String label) {
        String recognized = normalize(parsed.fields().get(field));
        if (recognized.isEmpty() || !payload.containsKey(key)) return;
        String submitted = normalize(payload.get(key));
        if (!recognized.equals(submitted))
            throw new ApiException(409, "CONTRACT_FIELD_MISMATCH",
                    "合同中的" + label + "与本次办理资料不一致，请重新核对");
    }

    private static String normalizeTerm(String value) {
        String text = normalize(value).toLowerCase(Locale.ROOT);
        if (text.equals("固定期限") || text.equals("fixed") || text.equals("fixed_term")) return "fixed";
        if (text.equals("无固定期限") || text.equals("open") || text.equals("open_ended")) return "open";
        return "";
    }

    private static String normalize(String value) {
        return value == null ? "" : value.strip();
    }

    private static String normalize(Object value) {
        return value == null ? "" : String.valueOf(value).strip();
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

    public record Parsed(String fileName, int byteSize, String sha256, Map<String, String> fields, byte[] content) {
        public Parsed {
            fields = Map.copyOf(fields);
            content = content.clone();
        }
    }
}
