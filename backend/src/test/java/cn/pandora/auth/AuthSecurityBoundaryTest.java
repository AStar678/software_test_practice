package cn.pandora.auth;

import cn.pandora.common.ApiException;
import cn.pandora.common.Db;
import cn.pandora.common.Events;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;

import javax.sql.DataSource;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.*;

class AuthSecurityBoundaryTest {
    private final ObjectMapper mapper = new ObjectMapper();

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = "Bearer fixture-unknown-session")
    void missingOrUnknownSessionCannotReachBusinessHandler(String authorization) throws Exception {
        Db db = mock(Db.class);
        when(db.find(startsWith("SELECT p.*,s.purpose"), anyString())).thenReturn(null);
        var filter = new AuthFilter(new AuthService(db, mock(Access.class), mock(Events.class)), mapper);
        var request = new MockHttpServletRequest("GET", "/api/v1/tasks");
        if (authorization != null) request.addHeader("Authorization", authorization);
        var response = new MockHttpServletResponse();

        filter.doFilter(request, response, (req, res) -> {
            throw new AssertionError("Unauthenticated request reached the business handler");
        });

        assertEquals(401, response.getStatus());
        assertEquals("UNAUTHENTICATED", mapper.readTree(response.getContentAsByteArray()).path("code").asText());
    }

    @Test
    void loginBindsAnAccountNameWithAnApostropheAsOneJdbcValue() throws Exception {
        String accountName = "O'Neil";
        String query = "SELECT a.*,'admin' AS account_type FROM admin_accounts a JOIN principals p "
                + "ON p.organization_id=a.organization_id AND p.id=a.id "
                + "WHERE a.account_name=? AND a.active=1 AND p.active=1 AND p.account_type='admin'";
        DataSource dataSource = mock(DataSource.class);
        Connection connection = mock(Connection.class);
        PreparedStatement statement = mock(PreparedStatement.class);
        ResultSet rows = mock(ResultSet.class);
        when(dataSource.getConnection()).thenReturn(connection);
        when(connection.prepareStatement(query)).thenReturn(statement);
        when(statement.executeQuery()).thenReturn(rows);
        when(rows.next()).thenReturn(false);
        var db = new Db(new JdbcTemplate(dataSource), mapper);
        var auth = new AuthService(db, mock(Access.class), mock(Events.class));

        ApiException error = assertThrows(ApiException.class, () -> auth.login(Map.of(
                "accountType", "admin", "accountName", accountName, "password", "Fixture@123456")));

        assertEquals(401, error.status);
        assertEquals("BAD_CREDENTIALS", error.code);
        var order = inOrder(connection, statement);
        order.verify(connection).prepareStatement(query);
        order.verify(statement).setString(1, accountName);
        order.verify(statement).executeQuery();
        verify(connection, times(1)).prepareStatement(anyString());
    }
}
