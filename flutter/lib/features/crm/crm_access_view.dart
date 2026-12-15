import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';
import 'crm_providers.dart';

class CrmAccessView extends ConsumerStatefulWidget {
  const CrmAccessView({super.key, required this.access, required this.title,
    required this.child});

  final CrmAccess access;
  final String title;
  final Widget child;

  @override
  ConsumerState<CrmAccessView> createState() => _CrmAccessViewState();
}

class _CrmAccessViewState extends ConsumerState<CrmAccessView>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(crmSummaryProvider);
  }

  @override
  Widget build(BuildContext context) {
    final epoch = ref.watch(accountEpochProvider);
    final summary = ref.watch(crmSummaryProvider);
    if (ref.watch(crmAccessProvider(widget.access))) {
      return KeyedSubtree(key: ValueKey((epoch, widget.access)), child: widget.child);
    }
    return PandoraPage(
      title: widget.title,
      showBack: true,
      child: summary.isLoading ? const LoadingView()
        : summary.hasError ? ErrorView(error: summary.error!,
            onRetry: () => ref.invalidate(crmSummaryProvider))
        : const EmptyView(message: '当前账号无权查看'),
    );
  }
}
