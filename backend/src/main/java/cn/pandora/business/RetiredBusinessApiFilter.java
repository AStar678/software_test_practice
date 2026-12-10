package cn.pandora.business;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;

/** The previous coarse-grained workspace cannot be used to bypass CRM field grants. */
@Component
@Order(1)
public class RetiredBusinessApiFilter extends OncePerRequestFilter {
    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response,
                                    FilterChain chain) throws ServletException, IOException {
        String path = request.getRequestURI();
        if (path.equals("/api/v1/business") || path.startsWith("/api/v1/business/")) {
            response.setStatus(HttpServletResponse.SC_GONE);
            response.setContentType("application/json;charset=UTF-8");
            response.getWriter().write("{\"code\":\"LEGACY_BUSINESS_RETIRED\","
                    + "\"message\":\"请使用客户管理入口\"}");
            return;
        }
        chain.doFilter(request, response);
    }
}
