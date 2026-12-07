package cn.pandora.crm;

import org.apache.poi.ss.usermodel.Cell;
import org.apache.poi.ss.usermodel.CellType;
import org.apache.poi.ss.usermodel.DataFormatter;
import org.apache.poi.ss.usermodel.DateUtil;
import org.apache.poi.ss.usermodel.FormulaError;
import org.apache.poi.ss.usermodel.Row;
import org.apache.poi.ss.usermodel.Sheet;
import org.apache.poi.ss.usermodel.Workbook;
import org.apache.poi.ss.usermodel.WorkbookFactory;
import org.apache.poi.ss.util.CellReference;
import org.apache.poi.xssf.usermodel.XSSFWorkbook;
import org.springframework.stereotype.Component;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * Value-only workbook reader. Formulas are never evaluated: a formula cell contributes the value
 * Excel stored as its cached result. The reader applies the cell's existing number format so that an
 * identifier formatted with leading zeros keeps them. Header validation belongs to the import
 * planner; the reader returns the raw (trimmed) header labels so the planner can report row/column
 * locations.
 */
@Component
public class CrmExcelReader {
    public static final int MAX_SHEETS = 20;
    public static final int MAX_ROWS = 5000;
    public static final int MAX_COLUMNS = 64;
    public static final int MAX_BYTES = 8 * 1024 * 1024;

    public enum Kind { EMPTY, TEXT, NUMBER, DATE, BOOLEAN, ERROR }

    public record CellValue(String display, Kind kind, Double number, LocalDate date,
                            LocalDateTime dateTime, String format) {
        public static final CellValue EMPTY = new CellValue("", Kind.EMPTY, null, null, null, null);
        public boolean empty() { return kind == Kind.EMPTY || (display == null || display.isBlank()); }
        public String text() { return display == null ? "" : display; }
    }

    public record RowValue(int rowNo, List<CellValue> cells) {}

    public record SheetValue(String name, List<String> headers, List<RowValue> rows) {}

    public record SheetInfo(String name, int index) {}

    public static class ExcelException extends RuntimeException {
        public final String code;

        public ExcelException(String code, String message) {
            super(message);
            this.code = code;
        }
    }

    public List<SheetInfo> sheets(byte[] content) {
        try (Workbook workbook = open(content)) {
            List<SheetInfo> result = new ArrayList<>();
            for (int i = 0; i < workbook.getNumberOfSheets(); i++)
                result.add(new SheetInfo(workbook.getSheetName(i), i));
            return result;
        } catch (IOException error) {
            throw new ExcelException("INVALID_WORKBOOK", "无法读取 Excel 工作簿");
        }
    }

    public SheetValue read(byte[] content, String sheetName) {
        try (Workbook workbook = open(content)) {
            Sheet sheet;
            if (sheetName == null || sheetName.isBlank()) {
                if (workbook.getNumberOfSheets() == 0)
                    throw new ExcelException("EMPTY_WORKBOOK", "工作簿没有工作表");
                sheet = workbook.getSheetAt(0);
            } else {
                sheet = workbook.getSheet(sheetName);
                if (sheet == null) throw new ExcelException("SHEET_NOT_FOUND", "工作表不存在：" + sheetName);
            }
            List<String> headers = headers(sheet);
            List<RowValue> rows = rows(sheet, headers.size());
            return new SheetValue(sheet.getSheetName(), headers, rows);
        } catch (IOException error) {
            throw new ExcelException("INVALID_WORKBOOK", "无法读取 Excel 工作簿");
        }
    }

    /** Header row for a source template; 用户名称 is always placed in the second column. */
    public byte[] template(List<CrmCatalog.Field> fields, String sheetName) {
        List<CrmCatalog.Field> ordered = new ArrayList<>(fields.stream()
                .filter(CrmCatalog.Field::active).filter(CrmCatalog.Field::importColumn)
                .sorted(java.util.Comparator.comparing(CrmCatalog.Field::section).reversed()
                        .thenComparingInt(CrmCatalog.Field::displayOrder)
                        .thenComparing(CrmCatalog.Field::key))
                .toList());
        CrmCatalog.Field matching = ordered.stream().filter(CrmCatalog.Field::matchingKey).findFirst().orElse(null);
        if (matching != null && ordered.size() > 1) {
            ordered.remove(matching);
            ordered.add(1, matching);
        }
        try (XSSFWorkbook workbook = new XSSFWorkbook()) {
            Sheet sheet = workbook.createSheet(safeSheetName(sheetName));
            Row header = sheet.createRow(0);
            var bold = workbook.createFont();
            bold.setBold(true);
            var style = workbook.createCellStyle();
            style.setFont(bold);
            for (int i = 0; i < ordered.size(); i++) {
                Cell cell = header.createCell(i);
                cell.setCellValue(ordered.get(i).header());
                cell.setCellStyle(style);
                sheet.setColumnWidth(i, Math.min(60, Math.max(12, ordered.get(i).header().length() * 2 + 4)) * 256);
            }
            sheet.createFreezePane(0, 1);
            ByteArrayOutputStream output = new ByteArrayOutputStream();
            workbook.write(output);
            return output.toByteArray();
        } catch (IOException error) {
            throw new ExcelException("TEMPLATE_FAILED", "无法生成来源模板");
        }
    }

    /** One-based spreadsheet column number to letters (1 -> A, 16 -> P). */
    public static String column(int number) {
        return CellReference.convertNumToColString(Math.max(0, number - 1));
    }

    private Workbook open(byte[] content) throws IOException {
        if (content == null || content.length == 0)
            throw new ExcelException("INVALID_WORKBOOK", "请选择 Excel 文件");
        if (content.length > MAX_BYTES)
            throw new ExcelException("WORKBOOK_TOO_LARGE", "Excel 文件不能超过 8 MiB");
        try {
            Workbook workbook = WorkbookFactory.create(new ByteArrayInputStream(content));
            if (workbook.getNumberOfSheets() > MAX_SHEETS) {
                workbook.close();
                throw new ExcelException("TOO_MANY_SHEETS", "工作表数量超过 " + MAX_SHEETS + " 个");
            }
            return workbook;
        } catch (org.apache.poi.EncryptedDocumentException error) {
            throw new ExcelException("ENCRYPTED_WORKBOOK", "不支持加密的 Excel 文件");
        } catch (IllegalArgumentException error) {
            throw new ExcelException("INVALID_WORKBOOK", "Excel 文件格式不正确");
        }
    }

    private List<String> headers(Sheet sheet) {
        Row row = sheet.getRow(0);
        if (row == null || row.getLastCellNum() <= 0) return List.of();
        int columns = row.getLastCellNum();
        if (columns > MAX_COLUMNS)
            throw new ExcelException("TOO_MANY_COLUMNS", "列数超过 " + MAX_COLUMNS + " 列");
        List<String> headers = new ArrayList<>();
        for (int i = 0; i < columns; i++) headers.add(trim(value(row.getCell(i)).text()));
        return headers;
    }

    private List<RowValue> rows(Sheet sheet, int columns) {
        if (sheet.getPhysicalNumberOfRows() > MAX_ROWS + 1)
            throw new ExcelException("TOO_MANY_ROWS", "数据行超过 " + MAX_ROWS + " 行");
        List<RowValue> result = new ArrayList<>();
        for (Row row : sheet) {
            if (row.getRowNum() == 0) continue;
            List<CellValue> cells = new ArrayList<>(columns);
            boolean any = false;
            for (int i = 0; i < columns; i++) {
                CellValue cell = value(row.getCell(i));
                cells.add(cell);
                any |= !cell.empty();
            }
            if (!any) continue;
            result.add(new RowValue(row.getRowNum() + 1, cells));
            if (result.size() > MAX_ROWS)
                throw new ExcelException("TOO_MANY_ROWS", "数据行超过 " + MAX_ROWS + " 行");
        }
        return result;
    }

    private CellValue value(Cell cell) {
        if (cell == null) return CellValue.EMPTY;
        CellType type = cell.getCellType();
        if (type == CellType.FORMULA) type = cell.getCachedFormulaResultType();
        return switch (type) {
            case STRING -> new CellValue(cell.getStringCellValue(), Kind.TEXT, null, null, null, null);
            case NUMERIC -> numeric(cell);
            case BOOLEAN -> new CellValue(Boolean.toString(cell.getBooleanCellValue()), Kind.BOOLEAN,
                    null, null, null, null);
            case ERROR -> new CellValue(FormulaError.forInt(cell.getErrorCellValue()).getString(), Kind.ERROR,
                    null, null, null, null);
            default -> CellValue.EMPTY;
        };
    }

    private CellValue numeric(Cell cell) {
        String format = formatString(cell);
        double value = cell.getNumericCellValue();
        String display = formatted(value, cell.getCellStyle().getDataFormat(), format);
        if (DateUtil.isCellDateFormatted(cell)) {
            LocalDateTime dateTime = cell.getLocalDateTimeCellValue();
            boolean withTime = hasTime(format);
            return new CellValue(display, Kind.DATE, value, withTime ? null : dateTime.toLocalDate(),
                    withTime ? dateTime : null, format);
        }
        return new CellValue(display, Kind.NUMBER, value, null, null, format);
    }

    private String formatString(Cell cell) {
        String format = cell.getCellStyle() == null ? null : cell.getCellStyle().getDataFormatString();
        return format == null || format.isBlank() ? "General" : format;
    }

    private String formatted(double value, int formatIndex, String format) {
        try {
            return new DataFormatter(Locale.ROOT).formatRawCellContents(value, formatIndex, format);
        } catch (RuntimeException error) {
            return BigDecimal.valueOf(value).stripTrailingZeros().toPlainString();
        }
    }

    private static boolean hasTime(String format) {
        String lower = format == null ? "" : format.toLowerCase(Locale.ROOT).replace("\"", "");
        return lower.contains("h") || lower.contains("s") || lower.contains("am/pm");
    }

    private static String safeSheetName(String raw) {
        String name = raw == null ? "" : raw.replaceAll("[\\\\/?*\\[\\]:]", " ").strip();
        if (name.isEmpty()) name = "模板";
        return name.length() > 31 ? name.substring(0, 31) : name;
    }

    private static String trim(String value) {
        return value == null ? "" : value.strip();
    }
}
