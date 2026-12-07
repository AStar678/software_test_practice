package cn.pandora.crm;

import org.apache.poi.ss.usermodel.Row;
import org.apache.poi.ss.usermodel.Sheet;
import org.apache.poi.ss.usermodel.Workbook;
import org.apache.poi.ss.usermodel.WorkbookFactory;
import org.apache.poi.xssf.usermodel.XSSFWorkbook;
import org.junit.jupiter.api.Test;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;

/** The parser reads cell values/formats only; it never evaluates formulas. */
class CrmExcelReaderTest {
    private final CrmExcelReader reader = new CrmExcelReader();

    @Test
    void readsLeadingZerosDatesAndAmountsByValue() throws Exception {
        byte[] book;
        try (XSSFWorkbook workbook = new XSSFWorkbook()) {
            Sheet sheet = workbook.createSheet("订单");
            Row header = sheet.createRow(0);
            for (int i = 0; i < 5; i++) header.createCell(i).setCellValue(List.of(
                    "用户名称", "交易单号", "快递单号", "会员到期日", "下单时间").get(i));
            Row row = sheet.createRow(1);
            row.createCell(0).setCellValue("青禾文创");
            row.createCell(1).setCellValue("00045");
            var zeroStyle = workbook.createCellStyle();
            zeroStyle.setDataFormat(workbook.createDataFormat().getFormat("00000"));
            var zeros = row.createCell(2);
            zeros.setCellValue(123);
            zeros.setCellStyle(zeroStyle);
            var dateStyle = workbook.createCellStyle();
            dateStyle.setDataFormat(workbook.createDataFormat().getFormat("yyyy-mm-dd"));
            var date = row.createCell(3);
            date.setCellValue(LocalDate.of(2027, 6, 30));
            date.setCellStyle(dateStyle);
            var dateTimeStyle = workbook.createCellStyle();
            dateTimeStyle.setDataFormat(workbook.createDataFormat().getFormat("yyyy-mm-dd hh:mm:ss"));
            var dateTime = row.createCell(4);
            dateTime.setCellValue(LocalDateTime.of(2026, 11, 1, 10, 30));
            dateTime.setCellStyle(dateTimeStyle);
            ByteArrayOutputStream output = new ByteArrayOutputStream();
            workbook.write(output);
            book = output.toByteArray();
        }

        CrmExcelReader.SheetValue sheet = reader.read(book, "订单");
        assertEquals(List.of("用户名称", "交易单号", "快递单号", "会员到期日", "下单时间"), sheet.headers());
        CrmExcelReader.RowValue row = sheet.rows().getFirst();
        assertEquals(2, row.rowNo());
        assertEquals("青禾文创", row.cells().get(0).text());
        assertEquals("00045", row.cells().get(1).text());
        assertEquals(CrmExcelReader.Kind.TEXT, row.cells().get(1).kind());
        assertEquals("00123", row.cells().get(2).display());
        assertEquals(CrmExcelReader.Kind.NUMBER, row.cells().get(2).kind());
        assertEquals(LocalDate.of(2027, 6, 30), row.cells().get(3).date());
        assertEquals(CrmExcelReader.Kind.DATE, row.cells().get(3).kind());
        assertEquals(LocalDateTime.of(2026, 11, 1, 10, 30), row.cells().get(4).dateTime());
        assertEquals(CrmExcelReader.Kind.DATE, row.cells().get(4).kind());
    }

    @Test
    void reportsMissingSheetAndListsEverySheet() throws Exception {
        byte[] book = workbook("第一页", "第二页");
        assertEquals(List.of("第一页", "第二页"), reader.sheets(book).stream()
                .map(CrmExcelReader.SheetInfo::name).toList());
        var error = org.junit.jupiter.api.Assertions.assertThrows(CrmExcelReader.ExcelException.class,
                () -> reader.read(book, "不存在"));
        assertEquals("SHEET_NOT_FOUND", error.code);
    }

    @Test
    void generatedTemplatePutsUserNameSecondAndKeepsImportOrder() {
        List<CrmCatalog.Field> fields = List.of(
                new CrmCatalog.Field("serial_no", "序号", "text", "summary", true, false, false, false, true, true, 10),
                new CrmCatalog.Field("user_name", "用户名称", "text", "summary", true, true, false, true, true, true, 20),
                new CrmCatalog.Field("member_expiry", "会员到期日", "date", "summary", false, false, false, false, true, true, 30),
                new CrmCatalog.Field("order_no", "订单编号", "identifier", "detail", false, false, true, true, true, true, 10),
                new CrmCatalog.Field("record_status", "历史业务状态", "text", "detail", true, false, false, false, false, true, 920));
        byte[] book = reader.template(fields, "商城");
        try (Workbook workbook = WorkbookFactory.create(new ByteArrayInputStream(book))) {
            Sheet sheet = workbook.getSheet("商城");
            assertNotNull(sheet);
            Row header = sheet.getRow(0);
            assertEquals("序号", header.getCell(0).getStringCellValue());
            assertEquals("用户名称", header.getCell(1).getStringCellValue());
            assertEquals("会员到期日", header.getCell(2).getStringCellValue());
            assertEquals("订单编号", header.getCell(3).getStringCellValue());
            assertEquals(4, header.getLastCellNum(), "display-only fields are not template columns");
        } catch (Exception error) {
            throw new AssertionError(error);
        }
    }

    @Test
    void readsCachedFormulaResultsWithoutEvaluatingThem() throws Exception {
        byte[] book;
        try (XSSFWorkbook workbook = new XSSFWorkbook()) {
            Sheet sheet = workbook.createSheet("公式");
            Row header = sheet.createRow(0);
            header.createCell(0).setCellValue("用户名称");
            header.createCell(1).setCellValue("数量");
            Row row = sheet.createRow(1);
            row.createCell(0).setCellValue("公式客户");
            var formula = row.createCell(1);
            formula.setCellFormula("1+2");
            workbook.getCreationHelper().createFormulaEvaluator().evaluateFormulaCell(formula);
            ByteArrayOutputStream output = new ByteArrayOutputStream();
            workbook.write(output);
            book = output.toByteArray();
        }
        CrmExcelReader.SheetValue sheet = reader.read(book, "公式");
        CrmExcelReader.RowValue row = sheet.rows().getFirst();
        assertEquals("3", row.cells().get(1).display());
        assertEquals(CrmExcelReader.Kind.NUMBER, row.cells().get(1).kind());
    }

    private static byte[] workbook(String... sheetNames) throws Exception {
        try (XSSFWorkbook workbook = new XSSFWorkbook()) {
            for (String name : sheetNames) {
                Sheet sheet = workbook.createSheet(name);
                Row row = sheet.createRow(0);
                row.createCell(0).setCellValue("用户名称");
                sheet.createRow(1).createCell(0).setCellValue("测试");
            }
            ByteArrayOutputStream output = new ByteArrayOutputStream();
            workbook.write(output);
            return output.toByteArray();
        }
    }
}
