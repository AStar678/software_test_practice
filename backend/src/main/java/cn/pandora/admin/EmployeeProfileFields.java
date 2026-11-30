package cn.pandora.admin;

import cn.pandora.common.ApiException;

import java.util.Objects;
import java.util.regex.Pattern;

/**
 * Business format rules for a new or actually changed employee name and login phone.
 *
 * These rules are deliberately narrower than the legacy login key: a name is only Chinese Han
 * characters and ASCII letters, and a login phone is exactly eleven ASCII digits with no separators,
 * country code or plus sign. They are applied to onboarding and to administrator profile corrections
 * only. Existing rows are never rewritten, the authentication lookup keeps its historical
 * normalization, and an unchanged legacy value sent by an older client is accepted as-is.
 */
public final class EmployeeProfileFields {
    static final Pattern NAME = Pattern.compile("[\\p{IsHan}A-Za-z]+");
    static final Pattern LOGIN_PHONE = Pattern.compile("[0-9]{11}");

    private EmployeeProfileFields() {}

    /** Trimmed employee name after the existing required/length check, or a field-specific rejection. */
    public static String name(Object value) {
        String text = value == null ? "" : String.valueOf(value).strip();
        if (text.isEmpty()) throw invalid("姓名不能为空");
        // The existing length limit counts characters, not UTF-16 units: a supplementary-plane Han
        // character (for example U+20000) is one 字, exactly like the legacy text rule.
        if (text.codePointCount(0, text.length()) > 100) throw invalid("姓名最多100字");
        if (!NAME.matcher(text).matches()) throw invalid("姓名只能包含汉字和英文字母");
        return text;
    }

    /** Trimmed login phone that is exactly eleven ASCII digits. */
    public static String loginPhone(Object value) {
        String text = value == null ? "" : String.valueOf(value).strip();
        if (text.isEmpty()) throw invalid("登录手机号不能为空");
        if (!LOGIN_PHONE.matcher(text).matches()) throw invalid("登录手机号须为11位数字，不能包含区号、空格、字母或分隔符");
        return text;
    }

    /** True when the two values are the same legacy field content and therefore need no new-rule check. */
    public static boolean unchanged(Object submitted, Object stored) {
        return Objects.equals(submitted == null ? null : String.valueOf(submitted).strip(),
                stored == null ? null : String.valueOf(stored).strip());
    }

    public static boolean validName(String text) {
        return text != null && NAME.matcher(text).matches();
    }

    public static boolean validLoginPhone(String text) {
        return text != null && LOGIN_PHONE.matcher(text).matches();
    }

    private static ApiException invalid(String message) {
        return new ApiException(400, "INVALID_INPUT", message);
    }
}
