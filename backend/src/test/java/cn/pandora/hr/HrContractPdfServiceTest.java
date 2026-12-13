package cn.pandora.hr;

import cn.pandora.common.ApiException;
import org.apache.pdfbox.Loader;
import org.apache.pdfbox.pdmodel.PDDocument;
import org.apache.pdfbox.pdmodel.interactive.form.PDAcroForm;
import org.junit.jupiter.api.Test;

import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

class HrContractPdfServiceTest {
    private final HrContractPdfService service = new HrContractPdfService();

    @Test
    void templateHasAllVersionedFormFields() {
        HrContractPdfService.Parsed parsed = service.parse(service.template(), "template.pdf");
        assertEquals("v1", service.templateVersion());
        assertEquals(HrContractPdfService.FIELDS.size(), parsed.fields().size());
        assertTrue(parsed.fields().keySet().containsAll(HrContractPdfService.FIELDS));
        assertTrue(parsed.fields().values().stream().allMatch(String::isEmpty));
    }

    @Test
    void readsFilledFieldsAndRejectsMismatches() throws Exception {
        byte[] filled;
        try (PDDocument document = Loader.loadPDF(service.template())) {
            PDAcroForm form = document.getDocumentCatalog().getAcroForm();
            form.getField("employeeName").setValue("测试员工");
            form.getField("idCardNo").setValue("11010519491231002X");
            form.getField("loginPhone").setValue("13900000099");
            form.getField("actualHireDate").setValue("2026-12-11");
            form.getField("contractCode").setValue("TEST-HR-001");
            form.getField("termType").setValue("fixed");
            form.getField("contractStartDate").setValue("2026-12-11");
            form.getField("contractEndDate").setValue("2029-12-10");
            var out = new java.io.ByteArrayOutputStream();
            document.save(out);
            filled = out.toByteArray();
        }
        HrContractPdfService.Parsed parsed = service.parse(filled, "contract.pdf");
        assertEquals("测试员工", parsed.fields().get("employeeName"));
        assertEquals("2029-12-10", parsed.fields().get("contractEndDate"));
        assertEquals(64, parsed.sha256().length());

        Map<String,Object> matching = Map.of(
                "employeeName", "测试员工", "idCardNo", "11010519491231002X",
                "loginPhone", "13900000099", "hireDate", "2026-12-11",
                "contractCode", "TEST-HR-001", "startDate", "2026-12-11", "endDate", "2029-12-10");
        assertDoesNotThrow(() -> service.requireMatching(parsed, matching));
        assertThrows(ApiException.class, () -> service.requireMatching(parsed,
                Map.of("employeeName", "另一个员工", "contractCode", "TEST-HR-001")));
    }

    @Test
    void rejectsNonPdfAndOversizedContent() {
        assertThrows(ApiException.class, () -> service.parse("not a pdf".getBytes(), "bad.pdf"));
        assertThrows(ApiException.class, () -> service.parse(new byte[HrContractPdfService.MAX_PDF_BYTES + 1], "huge.pdf"));
    }
}
