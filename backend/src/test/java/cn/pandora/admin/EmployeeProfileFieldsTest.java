package cn.pandora.admin;

import cn.pandora.common.ApiException;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.*;

class EmployeeProfileFieldsTest {
    @Test
    void acceptsChineseAndEnglishLetters() {
        assertEquals("王小明", EmployeeProfileFields.name(" 王小明 "));
        assertEquals("Alice", EmployeeProfileFields.name("Alice"));
        assertEquals("王Alice", EmployeeProfileFields.name("王Alice"));
        assertTrue(EmployeeProfileFields.validName("王Alice"));
    }

    @Test
    void rejectsDigitsSpacesAndPunctuationInNames() {
        for (String invalid : new String[]{"王2", "王 小明", "王-小明", "王.", "A1", "", "   ", "王_小"}) {
            ApiException error = assertThrows(ApiException.class, () -> EmployeeProfileFields.name(invalid), invalid);
            assertEquals("INVALID_INPUT", error.code);
        }
        assertEquals("姓名最多100字", assertThrows(ApiException.class,
                () -> EmployeeProfileFields.name("王".repeat(101))).getMessage());
    }

    @Test
    void countsSupplementaryPlaneHanCharactersAsOneCharacterEach() {
        String han = "\uD840\uDC00"; // U+20000, a single Han character in two UTF-16 units.
        assertEquals(han.repeat(51), EmployeeProfileFields.name(han.repeat(51)));
        assertEquals(han.repeat(100), EmployeeProfileFields.name(han.repeat(100)));
        assertEquals("姓名最多100字", assertThrows(ApiException.class,
                () -> EmployeeProfileFields.name(han.repeat(101))).getMessage());
        // The ordinary limit is unchanged at the same character boundary.
        assertEquals("王".repeat(100), EmployeeProfileFields.name("王".repeat(100)));
        assertEquals("姓名最多100字", assertThrows(ApiException.class,
                () -> EmployeeProfileFields.name("王".repeat(101))).getMessage());
    }

    @Test
    void loginPhoneIsExactlyElevenAsciiDigitsWithoutRangeLimit() {
        assertEquals("13800000001", EmployeeProfileFields.loginPhone(" 13800000001 "));
        assertEquals("00000000000", EmployeeProfileFields.loginPhone("00000000000"));
        for (String invalid : new String[]{"1380000000", "138000000001", "138-0000-0001", "+8613800000001",
                "138 0000 0001", "1380000000a", "", "  "}) {
            ApiException error = assertThrows(ApiException.class, () -> EmployeeProfileFields.loginPhone(invalid), invalid);
            assertEquals("INVALID_INPUT", error.code);
            assertTrue(error.getMessage().contains("手机号"));
        }
    }

    @Test
    void unchangedLegacyValuesCompareAfterTrimming() {
        assertTrue(EmployeeProfileFields.unchanged(" 王2 ", "王2"));
        assertTrue(EmployeeProfileFields.unchanged(" 138-0000-0001 ", "138-0000-0001"));
        assertFalse(EmployeeProfileFields.unchanged("王3", "王2"));
        assertFalse(EmployeeProfileFields.unchanged(null, "王2"));
        // No new rule is applied here: the caller only uses this to skip validation for a legacy value.
        assertFalse(EmployeeProfileFields.validName("王2"));
        assertTrue(EmployeeProfileFields.validLoginPhone("13800000001"));
        assertFalse(EmployeeProfileFields.validLoginPhone("1380000000"));
    }
}
