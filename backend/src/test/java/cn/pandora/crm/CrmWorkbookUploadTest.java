package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.auth.AuthFilter;
import cn.pandora.auth.AuthService;
import cn.pandora.common.ApiAdvice;
import cn.pandora.common.Db;
import cn.pandora.common.ModuleWrites;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.util.List;

import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.multipart;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

class CrmWorkbookUploadTest {
    private static final String PATH = "/api/v1/admin/crm/imports/workbook";
    private static final String XLSX = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
    private final CrmExcelReader reader = new CrmExcelReader();
    private final Db db = mock(Db.class);
    private final ModuleWrites writes = mock(ModuleWrites.class);
    private final MockMvc mvc = mvc();

    private MockMvc mvc() {
        CrmCatalog catalog = mock(CrmCatalog.class);
        Clock clock = Clock.systemUTC();
        var permissions = new CrmPermissions(db, catalog, clock);
        var imports = new CrmImportService(db, permissions, catalog, reader, clock);
        var auth = mock(AuthService.class);
        when(auth.authenticate("fixture-admin")).thenReturn(new Actor("admin", "company", "admin", null, null, 0));
        when(auth.authenticate("fixture-employee")).thenReturn(new Actor("employee", "company", "employee", null, null, 0));
        return MockMvcBuilders.standaloneSetup(new CrmImportController(imports, permissions, writes))
                .addFilters(new AuthFilter(auth, new ObjectMapper()))
                .setControllerAdvice(new ApiAdvice())
                .build();
    }

    @Test
    void administratorCanInspectAValidWorkbookWithoutDatabaseWrites() throws Exception {
        mvc.perform(multipart(PATH).file(workbook(reader.template(List.of(), "订单")))
                        .header("Authorization", "Bearer fixture-admin"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.sheets[0].name").value("订单"));
        verifyNoInteractions(db, writes);
    }

    @Test
    void employeeCannotInspectAValidWorkbook() throws Exception {
        mvc.perform(multipart(PATH).file(workbook(reader.template(List.of(), "订单")))
                        .header("Authorization", "Bearer fixture-employee"))
                .andExpect(status().isForbidden())
                .andExpect(jsonPath("$.code").value("FORBIDDEN"));
        verifyNoInteractions(db, writes);
    }

    @Test
    void fileWithExcelNameAndMediaTypeStillRequiresWorkbookContent() throws Exception {
        mvc.perform(multipart(PATH).file(workbook("plain text".getBytes(StandardCharsets.UTF_8)))
                        .header("Authorization", "Bearer fixture-admin"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("INVALID_WORKBOOK"));
        verifyNoInteractions(db, writes);
    }

    @Test
    void workbookOneByteOverApplicationLimitIsRejected() throws Exception {
        mvc.perform(multipart(PATH).file(workbook(new byte[CrmExcelReader.MAX_BYTES + 1]))
                        .header("Authorization", "Bearer fixture-admin"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("WORKBOOK_TOO_LARGE"));
        verifyNoInteractions(db, writes);
    }

    private MockMultipartFile workbook(byte[] content) {
        return new MockMultipartFile("file", "orders.xlsx", XLSX, content);
    }
}
