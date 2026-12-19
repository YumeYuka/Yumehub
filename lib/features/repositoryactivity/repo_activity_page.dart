import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/ui/widgets/refreshable_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/profile/profile_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class RepoActivityPage extends ConsumerWidget {
  const RepoActivityPage({super.key, required this.owner, required this.repo});

  final String owner;
  final String repo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appPreferencesProvider).strings;
    return Scaffold(
      appBar: MoeBar(title: s.activity),
      body: RefreshableList<FeedEventItem>(
        load: () => ref.read(githubClientProvider).getRepoEvents(owner, repo),
        error: s.loadFailed,
        retry: s.retry,
        empty: EmptyStateView(message: s.noData),
        builder: (items) => ListView(
          physics: const MoeRefreshPhysics(),
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            YumehubGroupedSection(
              children: [
                for (final ev in items)
                  YumehubListRow(
                    leading: UserAvatar(
                      url: ev.actorAvatar,
                      name: ev.actorLogin,
                      size: 32,
                    ),
                    title: '${ev.actorLogin} ${ev.actionText}',
                    subtitle: formatRelativeTime(ev.createdAt, isZh: s.isZh),
                    onTap: () => Navigator.of(context).push(
                      MoePageRoute(
                        builder: (_) => ProfilePage(login: ev.actorLogin),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
