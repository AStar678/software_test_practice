import 'package:flutter/material.dart';

import '../../../core/theme/pandora_theme.dart';
import '../../../core/widgets/state_views.dart';

/// Shared ordinary-task presentation used by the normal task detail and the independent CRM
/// read-only task detail. CRM passes only the fields its own permission projection returned.
class TaskDisplayTitle extends StatelessWidget {
  const TaskDisplayTitle({super.key, required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Text(
    title,
    style: Theme.of(context).textTheme.titleLarge
        ?.copyWith(fontWeight: FontWeight.w600),
  );
}

class TaskDisplayStatuses extends StatelessWidget {
  const TaskDisplayStatuses({
    super.key,
    required this.done,
    required this.doing,
    required this.priority,
    required this.allDay,
    this.pending = false,
    this.executionRound = 1,
  });
  final bool done;
  final bool doing;
  final bool pending;
  final String priority;
  final bool allDay;
  final int executionRound;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      StatusBadge(
        label: done ? '已完成' : (doing ? '进行中' : '待开始'),
        color: done
            ? PandoraColors.completed
            : (doing ? PandoraColors.open : PandoraColors.muted),
      ),
      if (pending)
        const StatusBadge(
          label: '待审核',
          color: PandoraColors.pending,
          icon: Icons.hourglass_top,
        ),
      StatusBadge(
        label: PandoraColors.priorityLabel(priority),
        color: PandoraColors.priority(priority),
      ),
      if (allDay)
        const StatusBadge(
          label: '全天',
          color: PandoraColors.muted,
          icon: Icons.wb_sunny_outlined,
        ),
      if (executionRound > 1)
        StatusBadge(
          label: '第 $executionRound 轮',
          color: PandoraColors.open,
        ),
    ],
  );
}

class TaskDisplayMetaRow extends StatelessWidget {
  const TaskDisplayMetaRow({super.key, required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 56,
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: PandoraColors.muted),
          ),
        ),
        Expanded(child: child),
      ],
    ),
  );
}

class TaskDisplayDescription extends StatelessWidget {
  const TaskDisplayDescription({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '说明',
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: PandoraColors.muted),
        ),
        const SizedBox(height: 4),
        Text(text),
      ],
    ),
  );
}
