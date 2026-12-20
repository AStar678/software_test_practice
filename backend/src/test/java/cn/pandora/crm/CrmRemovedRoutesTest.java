package cn.pandora.crm;

import cn.pandora.auth.Actor;
import cn.pandora.common.ModuleWrites;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.util.Map;

import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

class CrmRemovedRoutesTest {
    @Test
    void retiredFlutterAndTemplateApisHaveNoHandler() throws Exception {
        CrmImportService imports = mock(CrmImportService.class);
        CrmPermissions permissions = mock(CrmPermissions.class);
        ModuleWrites writes = mock(ModuleWrites.class);
        var mvc = MockMvcBuilders.standaloneSetup(
                new CrmImportController(imports, permissions, writes),
                new CrmController(mock(CrmService.class), permissions, mock(CrmTaskQueryService.class),
                        mock(CrmFollowUpService.class), writes)).build();
        var file = new MockMultipartFile("file", "input.xlsx", "application/octet-stream", new byte[]{1});
        mvc.perform(get("/api/v1/crm/source-templates")).andExpect(status().isNotFound());
        mvc.perform(get("/api/v1/crm/reports/follow-ups")).andExpect(status().isNotFound());
        mvc.perform(get("/api/v1/crm/reports/assignees")).andExpect(status().isNotFound());
        mvc.perform(multipart("/api/v1/crm/imports").file(file)).andExpect(status().isNotFound());
        mvc.perform(multipart("/api/v1/crm/imports/workbook").file(file)).andExpect(status().isNotFound());
        mvc.perform(multipart("/api/v1/crm/pc-imports").file(file)).andExpect(status().isNotFound());
        mvc.perform(get("/api/v1/crm/customers/c1/audit")).andExpect(status().isNotFound());
        mvc.perform(post("/api/v1/crm/customers/c1/memberships").contentType("application/json")
                .content("{}")).andExpect(status().isNotFound());
        mvc.perform(put("/api/v1/crm/customers/c1/sources/annual_pass").contentType("application/json")
                .content("{}")).andExpect(status().isNotFound());
        Actor admin = new Actor("admin", "company", "admin", null, null, 0);
        when(imports.inspect(eq(admin), anyString(), any(byte[].class))).thenReturn(Map.of("sheets", java.util.List.of()));
        mvc.perform(multipart("/api/v1/admin/crm/imports/workbook").file(file).requestAttr("actor", admin))
                .andExpect(status().isOk());
    }
}
