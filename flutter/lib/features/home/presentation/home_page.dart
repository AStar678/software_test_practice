import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/company/company_date.dart';
import '../../../core/navigation/tab_refresh.dart';
import '../../../core/providers.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/pandora_theme.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/fading_name_text.dart';
import '../../../core/widgets/state_views.dart';
import '../../daily_items/presentation/daily_items_calendar.dart';
import '../../notifications/presentation/notifications_providers.dart';
import '../domain/home_data.dart';
import 'home_copy.dart';
import 'home_providers.dart';

/// 首页：事件纪、任务看板（各约三条预览，卡片不内滚）与每日事项连续月份。
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage>
    with WidgetsBindingObserver {
  final ScrollController _scrollController = ScrollController();
  final _calendarKey = GlobalKey<DailyItemsCalendarState>();
  final _visibleMonth = ValueNotifier<CompanyDate?>(null);
  Timer? _unreadTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _unreadTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) {
        unawaited(ref.read(unreadNotificationCountProvider.notifier).refresh());
      }
    });
  }

  @override
  void dispose() {
    _unreadTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.dispose();
    _visibleMonth.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(ref.read(unreadNotificationCountProvider.notifier).refresh());
    }
  }

  Future<void> _refreshUnread() async {
    await ref.read(unreadNotificationCountProvider.notifier).refresh();
  }

  Future<void> _openNotifications() async {
    await context.push(AppRoutes.notifications);
    if (mounted) await _refreshUnread();
  }

  void _setAnchor(CompanyDate date) =>
      _calendarKey.currentState?.goToDate(date);

  CompanyDate _anchorDate(CompanyDate fallback) =>
      _calendarKey.currentState?.anchorDate ?? fallback;

  void _onAnchorChanged(CompanyDate date) {
    _visibleMonth.value = date.firstDayOfMonth;
  }

  Future<void> _refresh() async {
    await Future.wait([
      ref.read(homeDataProvider.notifier).refresh(),
      _refreshUnread(),
      if (_calendarKey.currentState != null)
        _calendarKey.currentState!.refreshVisible(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    ref.listenTabRefresh(AppTab.home, () async {
      try {
        await _refresh();
      } catch (error) {
        if (context.mounted) showErrorSnack(context, error);
      }
    });
    final home = ref.watch(homeDataProvider);
    final businessDate = ref.watch(businessDateProvider);
    final unreadCount =
        ref.watch(unreadNotificationCountProvider).asData?.value ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: const PandoraPageMark(pageName: '首页'),
        actions: [
          IconButton(
            tooltip: '通知',
            icon: Badge(
              key: const ValueKey('home-notification-dot'),
              isLabelVisible: unreadCount > 0,
              smallSize: 8,
              backgroundColor: PandoraColors.overdue,
              child: const Icon(Icons.notifications_none),
            ),
            onPressed: _openNotifications,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: CustomScrollView(
            controller: _scrollController,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: home.when(
                    data: (data) => _HomeCards(data: data),
                    loading: () =>
                        const SizedBox(height: 220, child: LoadingView()),
                    error: (error, _) => SizedBox(
                      height: 220,
                      child: ErrorView(
                        error: error,
                        onRetry: () =>
                            ref.read(homeDataProvider.notifier).refresh(),
                      ),
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                sliver: SliverFillRemaining(
                  child: ClipRect(
                    key: const ValueKey('home-daily-items-section'),
                    child: CustomMultiChildLayout(
                      delegate: _DailyItemsSectionLayout(),
                      children: [
                        LayoutId(
                          id: _DailyItemsPart.header,
                          child: ValueListenableBuilder(
                            valueListenable: _visibleMonth,
                            builder: (context, month, _) => _DailyItemsHeader(
                              businessDate: businessDate,
                              anchor: month ?? businessDate,
                              onPrevious: () => _setAnchor(
                                _anchorDate(businessDate).addMonths(-1),
                              ),
                              onNext: () => _setAnchor(
                                _anchorDate(businessDate).addMonths(1),
                              ),
                              onToday: () => _setAnchor(businessDate),
                              onPick: () =>
                                  _openMonthPicker(_anchorDate(businessDate)),
                              onAdd: () => context.push(
                                '${AppRoutes.dailyItemNew}?date=${businessDate.iso}',
                              ),
                            ),
                          ),
                        ),
                        LayoutId(
                          id: _DailyItemsPart.calendar,
                          child: DailyItemsCalendar(
                            key: _calendarKey,
                            businessDate: businessDate,
                            onDaySelected: (day) =>
                                context.push(AppRoutes.dailyItemDay(day.iso)),
                            onAnchorChanged: _onAnchorChanged,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openMonthPicker(CompanyDate anchor) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(anchor.year, anchor.month, 1),
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(2040, 12, 31),
      helpText: '定位到年月',
      initialDatePickerMode: DatePickerMode.year,
      cancelText: '取消',
      confirmText: '定位',
    );
    if (picked != null && mounted) {
      _setAnchor(CompanyDate(picked.year, picked.month, 1));
    }
  }
}

enum _DailyItemsPart { header, calendar }

/// Measure the wrapping toolbar without a height limit, then give the date
/// list exactly the space that is currently visible in the home viewport.
/// When only the toolbar fits, the sliver can grow as the home page scrolls.
class _DailyItemsSectionLayout extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    final header = layoutChild(
      _DailyItemsPart.header,
      BoxConstraints.tightFor(width: size.width),
    );
    positionChild(_DailyItemsPart.header, Offset.zero);
    final calendarTop = header.height + 8;
    layoutChild(
      _DailyItemsPart.calendar,
      BoxConstraints.tightFor(
        width: size.width,
        height: math.max(0, size.height - calendarTop),
      ),
    );
    positionChild(_DailyItemsPart.calendar, Offset(0, calendarTop));
  }

  @override
  bool shouldRelayout(covariant _DailyItemsSectionLayout oldDelegate) => false;
}

class _HomeCards extends StatelessWidget {
  const _HomeCards({required this.data});

  final HomeData data;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _PreviewCard(
            title: '事件纪',
            emptyText: '暂无公司事件',
            onTap: () => context.push(AppRoutes.homeEvents),
            children: [
              for (var i = 0; i < data.companyItems.take(3).length; i++) ...[
                if (i > 0) const Divider(height: 1),
                _PreviewRow(
                  number: i + 1,
                  title: data.companyItems[i].body,
                  onTap: () => context.push(AppRoutes.homeEvents),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _PreviewCard(
            title: '任务看板',
            emptyText: '暂无待办任务',
            onTap: () => context.push(AppRoutes.homeBoard),
            children: [
              for (var i = 0; i < data.assignedTasks.take(3).length; i++) ...[
                if (i > 0) const Divider(height: 1),
                _PreviewRow(
                  number: i + 1,
                  title: data.assignedTasks[i].title,
                  fadeName: true,
                  trailing: Text(
                    PandoraColors.priorityLabel(data.assignedTasks[i].priority),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: PandoraColors.priority(
                        data.assignedTasks[i].priority,
                      ),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () => context.push(AppRoutes.homeBoard),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    required this.title,
    required this.emptyText,
    required this.children,
    required this.onTap,
  });

  final String title;
  final String emptyText;
  final List<Widget> children;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$title，点击查看完整清单',
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                if (children.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      emptyText,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: PandoraColors.muted),
                    ),
                  )
                else
                  ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({
    required this.number,
    required this.title,
    this.trailing,
    required this.onTap,
    this.fadeName = false,
  });

  final int number;
  final String title;
  final Widget? trailing;
  final VoidCallback onTap;

  /// 任务名使用末字渐隐；事件纪正文保持普通省略号。
  final bool fadeName;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            ListOrdinal(number),
            Expanded(
              child: fadeName
                  ? FadingNameText(title, maxLines: 2, style: homeCopyStyle)
                  : Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: homeCopyStyle,
                    ),
            ),
            if (trailing != null) ...[const SizedBox(width: 6), trailing!],
          ],
        ),
      ),
    );
  }
}

class _DailyItemsHeader extends StatelessWidget {
  const _DailyItemsHeader({
    required this.businessDate,
    required this.anchor,
    required this.onPrevious,
    required this.onNext,
    required this.onToday,
    required this.onPick,
    required this.onAdd,
  });

  final CompanyDate businessDate;
  final CompanyDate anchor;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToday;
  final VoidCallback onPick;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final titleStyle = Theme.of(context).textTheme.titleMedium
        ?.copyWith(fontWeight: FontWeight.w600);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('每日事项', style: titleStyle),
            IconButton(
              tooltip: '新建每日事项',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              onPressed: onAdd,
              icon: const Icon(Icons.add_circle_outline),
              color: PandoraColors.brand,
            ),
            TextButton(
              onPressed: onToday,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 36),
              ),
              child: const Text('今天'),
            ),
          ],
        ),
        Wrap(
          spacing: 2,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: '上个月',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              onPressed: onPrevious,
              icon: const Icon(Icons.chevron_left),
            ),
            TextButton(
              onPressed: onPick,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(0, 36),
              ),
              child: Text('${anchor.year}年${anchor.month}月'),
            ),
            IconButton(
              tooltip: '下个月',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              onPressed: onNext,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ],
    );
  }
}
