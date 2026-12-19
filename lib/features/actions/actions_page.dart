import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/ui/widgets/refreshable_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/workflow_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class ActionsPage extends ConsumerWidget {
  const ActionsPage({super.key, required this.owner, required this.repo});

  final String owner;
  final String repo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appPreferencesProvider).strings;

    return Scaffold(
      appBar: MoeBar(title: s.actions),
      body: RefreshableList<WorkflowRunItem>(
        load: () => ref.read(githubClientProvider).getWorkflowRuns(owner, repo),
        error: s.loadFailed,
        retry: s.retry,
        empty: EmptyStateView(message: s.noData),
        builder: (items) => ListView(
          physics: const MoeRefreshPhysics(),
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            YumehubGroupedSection(
              children: [
                for (final run in items)
                  YumehubListRow(
                    leading: WorkflowStatusIcon(run.conclusion ?? run.status),
                    title: run.name,
                    subtitle:
                        '#${run.runNumber} · ${run.headBranch} · ${run.actorLogin ?? ''} · ${formatRelativeTime(run.createdAt, isZh: s.isZh)}',
                    onTap: run.htmlUrl != null
                        ? () => launchUrl(
                            Uri.parse(run.htmlUrl!),
                            mode: LaunchMode.externalApplication,
                          )
                        : null,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
