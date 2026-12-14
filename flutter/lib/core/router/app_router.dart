import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/password_change_page.dart';
import '../../features/crm/crm_workspace_page.dart';
import '../../features/crm/crm_customer_page.dart';
import '../../features/crm/crm_source_pages.dart';
import '../../features/crm/crm_follow_up_page.dart';
import '../../features/crm/crm_task_pages.dart';
import '../../features/auth/presentation/login_page.dart';
import '../../features/approvals/presentation/approvals_pages.dart';
import '../../features/daily_items/presentation/daily_item_pages.dart';
import '../../features/daily_items/presentation/daily_items_day_page.dart';
import '../../features/home/presentation/home_lists.dart';
import '../../features/home/presentation/home_page.dart';
import '../../features/tasks/presentation/task_action_pages.dart';
import '../../features/tasks/presentation/task_detail_page.dart';
import '../../features/tasks/presentation/task_form_page.dart';
import '../../features/tasks/presentation/task_table_page.dart';
import '../../features/work_logs/presentation/work_logs_page.dart';
import '../../features/tags/presentation/tag_manage_page.dart';
import '../../features/notifications/presentation/notifications_page.dart';
import '../../features/notifications/presentation/notification_detail_page.dart';
import '../../features/people/presentation/people_page.dart';
import '../../features/profile/presentation/profile_pages.dart';
import '../../features/push/presentation/push_settings_page.dart';
import '../../features/schedule/presentation/task_calendar_page.dart';
import '../company/company_date.dart';
import '../../features/shell/destination_pages.dart';
import '../../features/shell/pandora_shell.dart';
import '../router/navigation_targets.dart';
import '../router/read_context.dart';
import '../providers.dart';
import '../session/session_manager.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>();

/// 全部路由集中注册：五分支 + 所有二级流程。
class AppRoutes {
  const AppRoutes._();

  static const login = '/login';
  static const password = '/password';
  static const sessionCheck = '/session-check';

  static const home = '/home';
  static const homeEvents = '/home/events';
  static const homeBoard = '/home/board';
  static const company = '/company';
  static const logs = '/logs';
  static const stats = '/stats';
  static const me = '/me';

  static const dailyItemNew = '/daily-items/new';
  static const dailyItemsDayPrefix = '/daily-items/day';
  static const dailyItemsDay = '$dailyItemsDayPrefix/:date';
  static String dailyItemDay(String iso) => '$dailyItemsDayPrefix/$iso';
  static const dailyItemPattern = '/daily-items/:id';
  static String dailyItem(String id) => '/daily-items/$id';

  static const taskNew = '/tasks/new';
  static const taskTable = '/tasks/table';
  static const taskPattern = '/tasks/:id';
  static String task(String id) => '/tasks/$id';
  static const taskEditPattern = '/tasks/:id/edit';
  static String taskEdit(String id) => '/tasks/$id/edit';
  static const taskReopenPattern = '/tasks/:id/reopen';
  static String taskReopen(String id) => '/tasks/$id/reopen';
  static const taskHandoverPattern = '/tasks/:id/handover';
  static String taskHandover(String id) => '/tasks/$id/handover';

  static const approvals = '/approvals';
  static const approvalPattern = '/approvals/:requestId';
  static String approval(String id) => '/approvals/$requestIdPrefix$id';
  static const requestIdPrefix = '';

  static const notifications = '/notifications';
  static const pushSettings = '/push';
  static const notificationPattern = '/notifications/:id';
  static const notificationTaskPattern = '/notifications/:id/task';
  static String notification(String id) => '/notifications/$id';

  static const people = '/people';
  static const personPattern = '/people/:id';
  static const personSchedulePattern = '/people/:id/schedule';
  static const personLogsPattern = '/people/:id/logs';
  static const personTaskPattern = '/people/:id/tasks/:taskId';
  static const personLogPattern = '/people/:id/logs/:logId';
  static const personApprovalPattern = '/people/:id/approvals/:requestId';
  static const logsNew = '/logs/new';
  static const logPattern = '/logs/:id';
  static const logEditPattern = '/logs/:id/edit';
  static String log(String id) => '/logs/$id';
  static String logEdit(String id) => '/logs/$id/edit';
  static const tags = '/tags';

  static const business = '/business';
  static const businessCustomers = '/business/customers';
  static const businessRecords = '/business/records';
  static const businessStats = '/business/stats';
  static const businessGrants = '/business/grants';
  static const businessRecordNew = '/business/records/new';
  static const businessRecordPattern = '/business/records/:id';
  static const businessRecordEditPattern = '/business/records/:id/edit';
  static const businessCustomerPattern = '/business/customers/:id';
  static const businessCustomerSourcePattern = '/business/customers/:id/sources/:sourceKey';
  static const businessCustomerSourceRecordPattern = '/business/customers/:id/sources/:sourceKey/records/:recordId';
  static const businessCustomerTasksPattern = '/business/customers/:id/tasks';
  static const businessCustomerTaskPattern = '/business/customers/:id/tasks/:taskId';
  static const businessCustomerFollowUpsPattern = '/business/customers/:id/follow-ups';
  static String businessCustomer(String id) => '/business/customers/$id';
  static String businessRecord(String id) => '/business/records/$id';
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final manager = ref.watch(sessionManagerProvider);
  ref.watch(accountEpochProvider);
  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: AppRoutes.home,
    refreshListenable: manager,
    redirect: (context, state) {
      final phase = manager.state.phase;
      final location = state.matchedLocation;
      final onAuthPage =
          location == AppRoutes.login ||
          location == AppRoutes.password ||
          location == AppRoutes.sessionCheck;

      if (phase == SessionPhase.bootstrapping ||
          phase == SessionPhase.checking) {
        // 登录请求由表单显示等待状态，保留输入及失败后的错误提示。
        if (phase == SessionPhase.checking && location == AppRoutes.login) {
          return null;
        }
        return location == AppRoutes.sessionCheck
            ? null
            : AppRoutes.sessionCheck;
      }
      if (phase == SessionPhase.unauthenticated ||
          phase == SessionPhase.expired) {
        return location == AppRoutes.login ? null : AppRoutes.login;
      }
      if (phase == SessionPhase.restricted) {
        return location == AppRoutes.password ? null : AppRoutes.password;
      }
      // 正常会话不应停留在登录/校验/改密页。
      if (onAuthPage) return AppRoutes.home;
      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginPage(),
      ),
      GoRoute(
        path: AppRoutes.password,
        builder: (context, state) => const PasswordChangePage(restricted: true),
      ),
      GoRoute(
        path: AppRoutes.sessionCheck,
        builder: (context, state) => const SessionCheckPage(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            PandoraShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                builder: (context, state) => const HomePage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.company,
                builder: (context, state) => const CompanyPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.logs,
                builder: (context, state) => const LogsPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.stats,
                builder: (context, state) => const StatsPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.me,
                builder: (context, state) => const MePage(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.business,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const CrmWorkspacePage(),
      ),
      GoRoute(
        path: AppRoutes.businessCustomers,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            const CrmWorkspacePage(section: 'customers'),
      ),
      GoRoute(
        path: AppRoutes.businessRecords,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            const CrmWorkspacePage(section: 'records'),
      ),
      GoRoute(
        path: AppRoutes.businessStats,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            const CrmWorkspacePage(section: 'report'),
      ),
      GoRoute(
        path: AppRoutes.businessGrants,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            const CrmWorkspacePage(section: 'grants'),
      ),
      GoRoute(
        path: AppRoutes.businessCustomerPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            CrmCustomerPage(customerId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.businessCustomerSourcePattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => CrmSourceListPage(
          customerId: state.pathParameters['id'] ?? '',
          sourceKey: state.pathParameters['sourceKey'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.businessCustomerSourceRecordPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => CrmSourceRecordPage(
          customerId: state.pathParameters['id'] ?? '',
          sourceKey: state.pathParameters['sourceKey'] ?? '',
          recordId: state.pathParameters['recordId'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.businessCustomerTasksPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => CrmCustomerTasksPage(
          customerId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.businessCustomerTaskPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => CrmCustomerTaskDetailPage(
          customerId: state.pathParameters['id'] ?? '',
          taskId: state.pathParameters['taskId'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.businessCustomerFollowUpsPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => CrmFollowUpsPage(
          customerId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.homeEvents,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const HomeEventsPage(),
      ),
      GoRoute(
        path: '${AppRoutes.homeEvents}/:id',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            HomeEventDetailPage(itemId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.homeBoard,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const HomeBoardPage(),
      ),
      GoRoute(
        path: AppRoutes.taskNew,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            TaskCreatePage(parentId: state.uri.queryParameters['parent'],
                customerId: state.uri.queryParameters['customerId']),
      ),
      GoRoute(
        path: AppRoutes.taskTable,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const TaskTablePage(),
      ),
      GoRoute(
        path: AppRoutes.taskPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => TaskDetailPage(
          taskId: state.pathParameters['id'] ?? '',
          readContext: const NormalReadContext(),
        ),
      ),
      GoRoute(
        path: AppRoutes.taskEditPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            TaskEditPage(taskId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.taskReopenPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            TaskReopenPage(taskId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.approvals,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const ApprovalsPage(),
      ),
      GoRoute(
        path: AppRoutes.approvalPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => ApprovalDetailPage(
          requestId: state.pathParameters['requestId'] ?? '',
          showWithdrawAction:
              state.uri.queryParameters['from'] != 'notification',
        ),
      ),
      GoRoute(
        path: AppRoutes.dailyItemNew,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final date = CompanyDate.tryParse(state.uri.queryParameters['date']);
          return DailyItemCreatePage(initialDate: date);
        },
      ),
      GoRoute(
        path: AppRoutes.dailyItemsDay,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final date = CompanyDate.tryParse(state.pathParameters['date']);
          return date == null
              ? const Scaffold(body: Center(child: Text('日期不正确')))
              : DailyItemsDayPage(date: date);
        },
      ),
      GoRoute(
        path: AppRoutes.dailyItemPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            DailyItemDetailPage(itemId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.notifications,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const NotificationsPage(),
      ),
      GoRoute(
        path: AppRoutes.pushSettings,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const PushSettingsPage(),
      ),
      GoRoute(
        path: AppRoutes.notificationPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => NotificationDetailPage(
          notificationId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.notificationTaskPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => HistoricalNotificationTaskPage(
          notificationId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.people,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const PeoplePage(),
      ),
      GoRoute(
        path: AppRoutes.personPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => ProfileDetailPage(
          personId: state.pathParameters['id'] ?? '',
          businessFallback: state.uri.queryParameters['from'] == 'business',
        ),
      ),
      GoRoute(
        path: AppRoutes.personSchedulePattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          final name = state.extra is String ? state.extra! as String : '所选人员';
          return TaskCalendarPage(
            assigneeId: id,
            personName: name,
            readContext: SubordinateReadContext(
              personId: id,
              personName: name,
              chainOrigin: AppRoutes.people,
            ),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.personLogsPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          final name = state.extra is String ? state.extra! as String : '所选人员';
          final readContext = SubordinateReadContext(
            personId: id,
            personName: name,
            chainOrigin: AppRoutes.people,
          );
          return WorkLogsPage(
            authorId: id,
            personName: '$name的日志',
            readContext: readContext,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.personTaskPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final readContext = NavigationTargets.subordinateFromRoute(
            state.pathParameters,
            state.uri.queryParameters,
            personParameter: 'id',
          );
          return TaskDetailPage(
            taskId: state.pathParameters['taskId'] ?? '',
            readContext: readContext,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.personLogPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final readContext = NavigationTargets.subordinateFromRoute(
            state.pathParameters,
            state.uri.queryParameters,
            personParameter: 'id',
          );
          return WorkLogDetailPage(
            logId: state.pathParameters['logId'] ?? '',
            readContext: readContext,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.personApprovalPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final readContext = NavigationTargets.subordinateFromRoute(
            state.pathParameters,
            state.uri.queryParameters,
            personParameter: 'id',
          );
          return ApprovalDetailPage(
            requestId: state.pathParameters['requestId'] ?? '',
            readContext: readContext,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.logsNew,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => WorkLogEditorPage(
          initialDate: CompanyDate.tryParse(state.uri.queryParameters['date']),
        ),
      ),
      GoRoute(
        path: AppRoutes.logEditPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) =>
            WorkLogEditorPage(logId: state.pathParameters['id']),
      ),
      GoRoute(
        path: AppRoutes.logPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => WorkLogDetailPage(
          logId: state.pathParameters['id'] ?? '',
          readContext: state.extra is ReadContext
              ? state.extra! as ReadContext
              : const NormalReadContext(),
        ),
      ),
      GoRoute(
        path: AppRoutes.tags,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const TagManagePage(),
      ),
    ],
  );
});
