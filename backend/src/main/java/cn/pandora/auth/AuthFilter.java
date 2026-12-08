package cn.pandora.auth;

import cn.pandora.common.*;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.servlet.*;
import jakarta.servlet.http.*;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;
import java.io.IOException;
import java.util.Map;
import java.util.Set;

/**
 * Authentication plus the forced-password-change gate (DEV-003).
 *
 * A session flagged `must_change_password` — a brand-new account or an administrator reset — may only
 * read its own identity, change its password, or log out. The gate lives in the filter, not in the
 * pages, so a direct business request, a refreshed token or a workspace loaded by URL cannot bypass it.
 */
@Component
public class AuthFilter extends OncePerRequestFilter {
    /** Exact method+path pairs a restricted session may still reach. */
    private static final Set<String> GATE_ALLOWED = Set.of(
            "GET /api/v1/auth/session",
            "POST /api/v1/auth/password",
            "DELETE /api/v1/auth/sessions/current");

    private final AuthService auth;private final ObjectMapper mapper;
    public AuthFilter(AuthService auth,ObjectMapper mapper) {this.auth=auth;this.mapper=mapper;}
    @Override protected void doFilterInternal(HttpServletRequest req,HttpServletResponse res,FilterChain chain) throws ServletException,IOException {
        res.setHeader("X-Content-Type-Options","nosniff");res.setHeader("X-Frame-Options","DENY");
        if(!req.getRequestURI().startsWith("/api/") || (req.getRequestURI().equals("/api/v1/auth/sessions") && req.getMethod().equals("POST"))) { chain.doFilter(req,res); return; }
        res.setHeader("Cache-Control","no-store");
        // Only these machine routes bypass user sessions; their controller checks X-Gateway-Token.
        boolean gateway=("GET".equals(req.getMethod()) && req.getRequestURI().equals("/api/v1/gateway/sms/pending"))
                || ("POST".equals(req.getMethod()) && req.getRequestURI().matches("/api/v1/gateway/sms/[A-Za-z0-9-]+/ack"));
        if(gateway) { chain.doFilter(req,res); return; }
        Actor actor;
        try {
            String header=req.getHeader("Authorization");
            String token=header!=null&&header.startsWith("Bearer ")?header.substring(7):null;
            actor=auth.authenticate(token); req.setAttribute("actor",actor); req.setAttribute("token",token);
        } catch(ApiException e) {
            res.setStatus(e.status);res.setContentType("application/json;charset=UTF-8");
            mapper.writeValue(res.getOutputStream(),Map.of("code",e.code,"message",e.getMessage()));return;
        }
        if(actor.mustChangePassword() && !GATE_ALLOWED.contains(req.getMethod()+" "+req.getRequestURI())) {
            res.setStatus(403);res.setContentType("application/json;charset=UTF-8");
            mapper.writeValue(res.getOutputStream(),Map.of("code","PASSWORD_CHANGE_REQUIRED",
                    "message","首次登录或管理员重置后必须修改密码，当前会话仅可改密或退出"));
            return;
        }
        boolean hrPath=req.getRequestURI().startsWith("/api/v1/hr/");
        String route=req.getMethod()+" "+req.getRequestURI();
        boolean personnelPath=actor.hrSession() && (route.equals("GET /api/v1/admin/organization-plans")
                || route.equals("POST /api/v1/admin/employees/search")
                || route.equals("POST /api/v1/admin/employees")
                || route.matches("GET /api/v1/admin/employees/[^/]+/offboarding")
                || route.matches("POST /api/v1/admin/employees/[^/]+/offboard"));
        boolean hrAllowed=req.getRequestURI().startsWith("/api/v1/auth/") || hrPath || personnelPath;
        if(actor.hrSession() && !hrAllowed) {
            res.setStatus(403);res.setContentType("application/json;charset=UTF-8");
            mapper.writeValue(res.getOutputStream(),Map.of("code","HR_SESSION_SCOPE_LIMITED",
                    "message","人事会话只能访问人事工作区和本人账号"));
            return;
        }
        if(hrPath && (!actor.hrSession() || actor.administrator())) {
            res.setStatus(403);res.setContentType("application/json;charset=UTF-8");
            mapper.writeValue(res.getOutputStream(),Map.of("code","HR_SESSION_REQUIRED",
                    "message","请使用员工人事入口登录后访问"));
            return;
        }
        if((hrPath || personnelPath) && !auth.hrAccessActive(actor.organizationId(),actor.id())) {
            res.setStatus(403);res.setContentType("application/json;charset=UTF-8");
            mapper.writeValue(res.getOutputStream(),Map.of("code","HR_ACCESS_REVOKED",
                    "message","人事工作区权限已撤销"));
            return;
        }
        // The shared official holiday labels are the one business-neutral read an independent
        // administrator may perform outside /admin; their employee-management console uses it too.
        boolean adminHolidayRead = actor.administrator() && "GET".equals(req.getMethod())
                && req.getRequestURI().matches("/api/v1/calendar/holidays/\\d{4}");
        if(actor.administrator() && !adminHolidayRead && !req.getRequestURI().startsWith("/api/v1/admin/")
                && !req.getRequestURI().startsWith("/api/v1/auth/")) {
            res.setStatus(403);res.setContentType("application/json;charset=UTF-8");
            mapper.writeValue(res.getOutputStream(),Map.of("code","BUSINESS_ROLE_REQUIRED",
                    "message","管理员请使用独立管理端"));return;
        }
        if(actor.business() && req.getRequestURI().startsWith("/api/v1/admin/") && !personnelPath) {
            res.setStatus(403);res.setContentType("application/json;charset=UTF-8");
            mapper.writeValue(res.getOutputStream(),Map.of("code","FORBIDDEN","message","需要独立管理员身份"));return;
        }
        if(actor.business() && "unplaced".equals(actor.role()) && !req.getRequestURI().startsWith("/api/v1/auth/")) {
            res.setStatus(409);res.setContentType("application/json;charset=UTF-8");
            mapper.writeValue(res.getOutputStream(),Map.of("code","ORGANIZATION_MAPPING_INCOMPLETE",
                    "message","固定组织位置尚未就绪，请管理员修复"));return;
        }
        chain.doFilter(req,res);
    }
}
