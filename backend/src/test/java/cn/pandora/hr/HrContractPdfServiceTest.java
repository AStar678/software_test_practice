package cn.pandora.hr;

import cn.pandora.common.ApiException;
import org.apache.pdfbox.Loader;
import org.apache.pdfbox.pdmodel.PDDocument;
import org.apache.pdfbox.pdmodel.interactive.form.PDAcroForm;
import org.apache.poi.xwpf.usermodel.XWPFDocument;
import org.apache.poi.xwpf.usermodel.XWPFParagraph;
import org.junit.jupiter.api.Test;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

class HrContractPdfServiceTest {
    private final HrContractPdfService service = new HrContractPdfService();

    @Test
    void docxTemplateHasAllFieldsAndIsBlank() {
        HrContractPdfService.Parsed parsed = service.parse(service.template(), "template.docx");
        assertEquals("v2", service.templateVersion());
        assertEquals("application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                parsed.mediaType());
        assertEquals(HrContractPdfService.FIELDS.size(), parsed.fields().size());
        assertTrue(parsed.fields().keySet().containsAll(HrContractPdfService.FIELDS));
        assertTrue(parsed.fields().values().stream().allMatch(String::isEmpty));
    }

    @Test
    void recognizesDeliveredExampleAndRejectsSalaryMismatches() throws Exception {
        Path example = Path.of("demo-assets", "劳动合同识别示例.docx");
        HrContractPdfService.Parsed parsed = service.parse(Files.readAllBytes(example), example.toString());
        assertEquals("林晓岚", parsed.fields().get("employeeName"));
        assertEquals("110105199203040023", parsed.fields().get("idCardNo"));
        assertEquals("13900000088", parsed.fields().get("loginPhone"));
        assertEquals("2026-12-01", parsed.fields().get("actualHireDate"));
        assertEquals("DEMO-LC-2026-001", parsed.fields().get("contractCode"));
        assertEquals("固定期限", parsed.fields().get("termType"));
        assertEquals("2026-12-01", parsed.fields().get("contractStartDate"));
        assertEquals("2029-11-30", parsed.fields().get("contractEndDate"));
        assertEquals("负责客户资料整理、门店运营支持及日常业务协作。", parsed.fields().get("workContent"));
        assertEquals("北京市朝阳区示例路88号", parsed.fields().get("workLocation"));
        assertEquals("试用期3个月，自2026年12月1日至2027年2月28日。", parsed.fields().get("probationPeriod"));
        assertEquals("试用期工资为人民币8000元/月。", parsed.fields().get("probationSalary"));
        assertEquals("正式工资为人民币10000元/月。", parsed.fields().get("regularSalary"));
        assertEquals("2026-11-28", parsed.fields().get("signingDate"));

        Map<String, Object> matching = new LinkedHashMap<>();
        matching.put("employeeName", "林晓岚");
        matching.put("idCardNo", "110105199203040023");
        matching.put("loginPhone", "13900000088");
        matching.put("hireDate", "2026-12-01");
        matching.put("contractCode", "DEMO-LC-2026-001");
        matching.put("startDate", "2026-12-01");
        matching.put("endDate", "2029-11-30");
        for (String field : HrContractPdfService.SUPPLEMENT_FIELDS) {
            matching.put(field, parsed.fields().get(field));
        }
        assertDoesNotThrow(() -> service.requireMatching(parsed, matching));
        Map<String, Object> wrongSalary = new LinkedHashMap<>(matching);
        wrongSalary.put("regularSalary", "正式工资为人民币9000元/月。");
        assertThrows(ApiException.class, () -> service.requireMatching(parsed, wrongSalary));
        Map<String, Object> wrongTerm = new LinkedHashMap<>(matching);
        wrongTerm.put("endDate", null);
        assertThrows(ApiException.class, () -> service.requireMatching(parsed, wrongTerm));
    }

    @Test
    void recognizesCrossRunParagraphsAndNormalizesChineseDates() throws Exception {
        byte[] docx;
        try (XWPFDocument document = new XWPFDocument();
             ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            XWPFParagraph name = document.createParagraph();
            name.createRun().setText("员工");
            name.createRun().setText("姓名：测试");
            name.createRun().setText("员工");
            XWPFParagraph date = document.createParagraph();
            date.createRun().setText("合同开始日：2026年12月11日");
            XWPFParagraph salary = document.createParagraph();
            salary.createRun().setText("正式工资：人民币 9000 元/月");
            XWPFParagraph empty = document.createParagraph();
            empty.createRun().setText("工作地点：________________");
            document.write(out);
            docx = out.toByteArray();
        }
        HrContractPdfService.Parsed parsed = service.parse(docx, "cross-run.docx");
        assertEquals("测试员工", parsed.fields().get("employeeName"));
        assertEquals("2026-12-11", parsed.fields().get("contractStartDate"));
        assertEquals("人民币 9000 元/月", parsed.fields().get("regularSalary"));
        assertEquals("", parsed.fields().get("workLocation"));
    }

    @Test
    void preservesLegacyPdfSupportAndMatching() throws Exception {
        byte[] filled;
        try (PDDocument document = Loader.loadPDF(service.templatePdf())) {
            PDAcroForm form = document.getDocumentCatalog().getAcroForm();
            form.getField("employeeName").setValue("测试员工");
            form.getField("idCardNo").setValue("11010519491231002X");
            form.getField("loginPhone").setValue("13900000099");
            form.getField("actualHireDate").setValue("2026-12-11");
            form.getField("contractCode").setValue("TEST-HR-001");
            form.getField("termType").setValue("fixed");
            form.getField("contractStartDate").setValue("2026-12-11");
            form.getField("contractEndDate").setValue("2029-12-10");
            var out = new ByteArrayOutputStream();
            document.save(out);
            filled = out.toByteArray();
        }
        HrContractPdfService.Parsed parsed = service.parse(filled, "contract.pdf");
        assertEquals(HrContractPdfService.PDF_MEDIA_TYPE, parsed.mediaType());
        assertEquals("测试员工", parsed.fields().get("employeeName"));
        assertEquals("2029-12-10", parsed.fields().get("contractEndDate"));
        assertEquals(64, parsed.sha256().length());
        assertDoesNotThrow(() -> service.requireMatching(parsed, Map.of(
                "employeeName", "测试员工", "idCardNo", "11010519491231002X",
                "loginPhone", "13900000099", "hireDate", "2026-12-11",
                "contractCode", "TEST-HR-001", "startDate", "2026-12-11", "endDate", "2029-12-10")));
        assertThrows(ApiException.class, () -> service.requireMatching(parsed,
                Map.of("employeeName", "另一个员工", "contractCode", "TEST-HR-001")));
    }

    @Test
    void rejectsInvalidOversizedAndUnsafeFiles() {
        assertThrows(ApiException.class, () -> service.parse("not a document".getBytes(), "bad.docx"));
        assertThrows(ApiException.class, () -> service.parse(new byte[HrContractPdfService.MAX_FILE_BYTES + 1], "huge.docx"));
        assertThrows(ApiException.class, () -> service.parse(new byte[]{'P', 'K', 3, 4, 1, 2}, "broken.docx"));
        byte[] plainZip;
        try (ByteArrayOutputStream out = new ByteArrayOutputStream();
             java.util.zip.ZipOutputStream zip = new java.util.zip.ZipOutputStream(out)) {
            zip.putNextEntry(new java.util.zip.ZipEntry("word/document.xml"));
            zip.write("<w:document/>".getBytes());
            zip.closeEntry();
            zip.putNextEntry(new java.util.zip.ZipEntry("vbaProject.bin"));
            zip.write(new byte[]{1, 2, 3});
            zip.closeEntry();
            zip.finish();
            plainZip = out.toByteArray();
        } catch (Exception error) {
            throw new IllegalStateException(error);
        }
        assertThrows(ApiException.class, () -> service.parse(plainZip, "macro.docx"));
    }
}
