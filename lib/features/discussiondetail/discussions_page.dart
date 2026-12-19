import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/ui/widgets/refreshable_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class DiscussionsPage extends ConsumerWidget {
  const DiscussionsPage({super.key, required this.owner, required this.repo});

  final String owner;
  final String repo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appPreferencesProvider).strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: MoeBar(title: s.discussions),
      body: RefreshableList<DiscussionItem>(
        load: () => ref.read(githubClientProvider).getDiscussions(owner, repo),
        error: s.loadFailed,
        retry: s.retry,
        empty: EmptyStateView(message: s.noData),
        builder: (items) => ListView(
          physics: const MoeRefreshPhysics(),
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            YumehubGroupedSection(
              children: [
                for (final d in items)
                  YumehubListRow(
                    leading: YumehubIconBadge(
                      icon: d.isAnswered
                          ? CupertinoIcons.checkmark_seal_fill
                          : CupertinoIcons.chat_bubble_2_fill,
                      color: d.isAnswered
                          ? YumehubColors.openGreen(isDark)
                          : YumehubColors.mergedPurple(
                              Theme.of(context).brightness == Brightness.dark,
                            ),
                    ),
                    title: d.title,
                    subtitle:
                        '${d.categoryName} · ${d.authorLogin} · ${formatRelativeTime(d.createdAt, isZh: s.isZh)}',
                    trailingText: '${d.commentsCount}',
                    onTap: () => Navigator.of(context).push(
                      MoePageRoute(
                        builder: (_) => DiscussionDetailPage(item: d),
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

class DiscussionDetailPage extends ConsumerWidget {
  const DiscussionDetailPage({super.key, required this.item});

  final DiscussionItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appPreferencesProvider).strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: MoeBar(title: '#${item.number}'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: YumehubColors.elevatedBackground(isDark),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    UserAvatar(
                      url: item.authorAvatar,
                      name: item.authorLogin,
                      size: 24,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${item.authorLogin} · ${item.categoryName} · ${formatRelativeTime(item.createdAt, isZh: s.isZh)}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: YumehubColors.secondaryText(isDark),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                YumehubMarkdownView(data: item.body),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
