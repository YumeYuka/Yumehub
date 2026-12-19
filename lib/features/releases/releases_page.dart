import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/ui/widgets/refreshable_list.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/files/device.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class ReleasesPage extends ConsumerWidget {
  const ReleasesPage({super.key, required this.owner, required this.repo});

  final String owner;
  final String repo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appPreferencesProvider).strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: MoeBar(title: s.releases),
      body: RefreshableList<ReleaseItem>(
        load: () => ref.read(githubClientProvider).getReleases(owner, repo),
        error: s.loadFailed,
        retry: s.retry,
        empty: EmptyStateView(message: s.noData, icon: CupertinoIcons.tag),
        placeholder: const Column(
          children: [
            CardSkeleton(CardShape.release),
            CardSkeleton(CardShape.release),
          ],
        ),
        builder: (items) => ListView.builder(
          physics: const MoeRefreshPhysics(),
          padding: const EdgeInsets.all(16),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final r = items[index];
            return Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: YumehubColors.elevatedBackground(isDark),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          r.name,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          r.tagName,
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${r.authorLogin ?? ''} · ${formatRelativeTime(r.publishedAt, isZh: s.isZh)}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: YumehubColors.secondaryText(isDark),
                    ),
                  ),
                  if (r.body != null && r.body!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    YumehubMarkdownView(data: r.body!),
                  ],
                  if (r.assets.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final a in r.assets)
                      DownloadAsset(
                        key: ValueKey(a.browserDownloadUrl),
                        url: a.browserDownloadUrl,
                        name: a.name,
                        bytes: a.size,
                        zh: s.isZh,
                      ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
