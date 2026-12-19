import 'package:yumehub/core/network/access_error.dart';
import 'discovery_page.dart';
export 'discovery_page.dart' show TrendingPage;
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/repository/repository_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

import 'feed_content.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/data/api/dashboard.dart';
import 'package:yumehub/features/profile/profile_page.dart';
import 'package:yumehub/features/releases/releases_page.dart';
import 'package:yumehub/features/workdetail/work_detail_page.dart';
import 'package:yumehub/features/discussiondetail/discussions_page.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/moe_selection_sheet.dart';

const _activityStarColor = Color(0xFFFFD60A);
Color _activityColor(String type, bool dark) => switch (type) {
  'FollowEvent' || 'CreateEvent' => YumehubColors.activityAccent(dark),
  'ReleaseEvent' ||
  'IssuesEvent' ||
  'DiscussionEvent' => YumehubColors.openGreen(dark),
  _ when type.startsWith('PullRequest') || type == 'ForkEvent' =>
    YumehubColors.mergedPurple(dark),
  'WatchEvent' => _activityStarColor,
  'PublicEvent' || 'MemberEvent' => YumehubColors.severe(dark),
  'RepositoryRecommendationEvent' ||
  'FollowRecommendationEvent' => YumehubColors.draftGray(dark),
  _ => YumehubColors.draftGray(dark),
};

class ExplorePage extends ConsumerStatefulWidget {
  const ExplorePage({super.key});
  @override
  ConsumerState<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends ConsumerState<ExplorePage>
    with AutomaticKeepAliveClientMixin {
  final events = <String, DashboardEvent>{};
  int request = 0;
  bool appending = false, loading = false, failed = false;
  String? cursor;
  @override
  bool get wantKeepAlive => true;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool more = false}) async {
    if (loading && (more || !appending)) return;
    final id = ++request;
    final login = ref.read(authProvider).activeLogin;
    if (login == null) return;
    setState(() {
      loading = true;
      appending = more;
      failed = false;
    });
    try {
      final page = await ref
          .read(githubClientProvider)
          .dashboard(login, cursor: more ? cursor : null);
      if (!mounted || id != request) return;
      setState(() {
        if (!more) events.clear();
        for (final e in page.items) {
          events[e.event.id] = e;
        }
        cursor = page.cursor;
      });
    } catch (error) {
      if (mounted && id == request) {
        setState(() {
          if (accessLost(error)) {
            events.clear();
            cursor = null;
            appending = false;
          }
          failed = true;
        });
      }
    } finally {
      if (mounted && id == request) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final prefs = ref.watch(appPreferencesProvider);
    final s = prefs.strings, zh = s.isZh;
    final rows =
        events.values.where((e) => prefs.feedFilters.contains(e.group)).toList()
          ..sort(
            (a, b) =>
                ((a.event.createdAt?.millisecondsSinceEpoch ?? 0) -
                    (b.event.createdAt?.millisecondsSinceEpoch ?? 0)) *
                (prefs.oldestFirst ? 1 : -1),
          );
    return MoeRootPage(
      title: s.tabExplore,
      onRefresh: load,
      action: MoeAction(
        LucideIcons.listFilter,
        zh ? '排序与筛选' : 'Sort & filter',
        () => showMoePanel<void>(
          context: context,
          builder: (_) => const _FeedFilter(),
        ),
      ),
      slivers: [
        SliverToBoxAdapter(
          child: YumehubGroupedSection(
            header: zh ? '发现' : 'Discover',
            children: [
              for (final featured in [false, true])
                YumehubListRow(
                  leading: YumehubIconBadge(
                    icon: featured ? LucideIcons.layoutGrid : LucideIcons.flame,
                    color: featured
                        ? YumehubColors.featured
                        : YumehubColors.trending,
                  ),
                  title: featured
                      ? (zh ? '精选仓库' : 'Featured repositories')
                      : s.trending,
                  onTap: () => Navigator.push(
                    context,
                    MoePageRoute(
                      builder: (_) => TrendingPage(featured: featured),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 40)),
        SkeletonSliver(
          ids: [for (final row in rows) row.event.id],
          loading: loading && (appending || events.isEmpty),
          appending: appending,
          placeholder: const CardSkeleton(CardShape.feed),
          itemBuilder: (context, index) => _FeedCard(
            key: ValueKey(rows[index].event.id),
            item: rows[index],
            zh: zh,
          ),
        ),
        SliverToBoxAdapter(
          child: loading
              ? null
              : failed
              ? ErrorRetryView(
                  message: s.loadFailed,
                  retryLabel: s.retry,
                  onRetry: () => load(more: appending),
                )
              : cursor != null
              ? TextButton(
                  onPressed: () => load(more: true),
                  child: Text(zh ? '加载更多动态' : 'Load more'),
                )
              : rows.isEmpty
              ? EmptyStateView(message: zh ? '暂无动态' : 'No activity yet')
              : null,
        ),
      ],
    );
  }
}

class _FeedFilter extends ConsumerStatefulWidget {
  const _FeedFilter();
  @override
  ConsumerState<_FeedFilter> createState() => _FeedFilterState();
}

class _FeedFilterState extends ConsumerState<_FeedFilter> {
  late final selected = ref.read(appPreferencesProvider).feedFilters.toSet();
  late bool oldest = ref.read(appPreferencesProvider).oldestFirst;
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    final options = {
      'Announcements': zh ? '公告' : 'Announcements',
      'Releases': zh ? '发布版本' : 'Releases',
      'Stars': zh ? '星标' : 'Stars',
      'Repositories': zh ? '仓库' : 'Repositories',
      'Follows': zh ? '关注' : 'Follows',
      'Suggestions': zh ? '建议' : 'Suggestions',
    };
    final all = options.keys.every(selected.contains);
    Widget row(String label, bool checked, VoidCallback select) =>
        MoeChoiceRow(label, selected: checked, onTap: () => setState(select));
    return MoeSelectionSheet(
      title: zh ? '排序与筛选' : 'Sort & filter',
      onSave: selected.isEmpty
          ? null
          : () async {
              final notifier = ref.read(appPreferencesProvider.notifier);
              await Future.wait([
                notifier.setOldestFirst(oldest),
                notifier.setFeedFilters(selected.toList()),
              ]);
              if (context.mounted && ModalRoute.isCurrentOf(context) == true) {
                Navigator.pop(context);
              }
            },
      sections: (term) {
        bool matches(String label) => label.toLowerCase().contains(term);
        final sorts = {
          false: zh ? '最新优先' : 'Newest first',
          true: zh ? '最早优先' : 'Oldest first',
        };
        final sortRows = [
          for (final e in sorts.entries)
            if (matches(e.value))
              row(e.value, oldest == e.key, () => oldest = e.key),
        ];
        final allLabel = zh ? '全部活动' : 'All activities';
        final activityRows = [
          if (matches(allLabel))
            row(allLabel, all, () => selected.addAll(options.keys)),
          for (final e in options.entries)
            if (matches(e.value))
              row(e.value, selected.contains(e.key), () {
                if (!selected.remove(e.key)) selected.add(e.key);
              }),
        ];
        return [
          if (sortRows.isNotEmpty)
            YumehubGroupedSection(
              header: zh ? '排序' : 'Sort',
              dividerIndent: 20,
              children: sortRows,
            ),
          if (activityRows.isNotEmpty)
            YumehubGroupedSection(
              header: zh ? '活动类型' : 'Activity type',
              dividerIndent: 20,
              children: activityRows,
            ),
        ];
      },
    );
  }
}

class _FeedCard extends ConsumerStatefulWidget {
  const _FeedCard({super.key, required this.item, required this.zh});
  final DashboardEvent item;
  final bool zh;
  @override
  ConsumerState<_FeedCard> createState() => _FeedCardState();
}

class _FeedCardState extends ConsumerState<_FeedCard> {
  bool busy = false;
  bool? updated;
  void push(Widget page) =>
      Navigator.push(context, MoePageRoute(builder: (_) => page));
  void open({bool repository = false}) {
    final item = widget.item, e = item.event;
    if (item.target != null) {
      push(ProfilePage(login: item.target));
      return;
    }
    final parts = e.repoName.split('/');
    if (parts.length != 2) return;
    final owner = parts.first, repo = parts.last;
    if (!repository) {
      if (e.type == 'ReleaseEvent') {
        push(ReleasesPage(owner: owner, repo: repo));
        return;
      }
      if (item.number != null) {
        if (e.type == 'DiscussionEvent') {
          push(
            DiscussionDetailPage(
              item: DiscussionItem(
                number: item.number!,
                title: item.title ?? '',
                body: item.description ?? '',
                authorLogin: e.actorLogin,
                authorAvatar: e.actorAvatar,
                categoryName: e.repoName,
                commentsCount: 0,
                isAnswered: false,
              ),
            ),
          );
          return;
        }
        push(
          WorkDetailPage(
            owner: owner,
            repo: repo,
            number: item.number!,
            title: item.title,
            isPullRequest: e.type == 'PullRequestEvent',
          ),
        );
        return;
      }
    }
    push(RepositoryPage(owner: owner, repo: repo));
  }

  Future<void> toggle(bool value) async {
    if (busy) return;
    final item = widget.item;
    if (!value && item.target != null) {
      final zh = widget.zh;
      final label = zh ? '取消关注' : 'Unfollow';
      final confirmed = await showCupertinoDialog<bool>(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: Text(label),
          content: Text(
            zh
                ? '将不再接收此用户的关注动态。'
                : 'You will no longer see activity from this user in your feed.',
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context, false),
              child: Text(zh ? '取消' : 'Cancel'),
            ),
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context, true),
              isDestructiveAction: true,
              child: Text(label),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true || widget.item.target != item.target) {
        return;
      }
    }
    setState(() => busy = true);
    final parts = item.event.repoName.split('/');
    try {
      final client = ref.read(githubClientProvider);
      if (item.target != null) {
        await client.setFollowing(item.target!, value);
      } else {
        await client.setStarred(parts.first, parts.last, value);
      }
      if (mounted) setState(() => updated = value);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.zh ? '操作失败，请重试' : 'Unable to update')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item, e = item.event, zh = widget.zh;
    final subject = item.target ?? e.repoName;
    final selected = updated ?? item.selected;
    final (icon, action) = switch (e.type) {
      'ReleaseEvent' => (
        LucideIcons.tag,
        zh ? '发布了 $subject 的新版本' : 'published a release in $subject',
      ),
      'WatchEvent' => (
        LucideIcons.star,
        zh ? '已向 1 个仓库添加星标' : 'starred a repository',
      ),
      'FollowEvent' => (
        LucideIcons.userStar,
        zh ? '关注了 $subject' : 'followed $subject',
      ),
      'PullRequestEvent' => (
        LucideIcons.gitMerge,
        zh ? '合并了 $subject 的拉取请求' : 'merged a pull request in $subject',
      ),
      'DiscussionEvent' => (
        LucideIcons.messagesSquare,
        zh ? '创建了 $subject 的讨论' : 'started a discussion in $subject',
      ),
      'ForkEvent' => (
        LucideIcons.gitFork,
        zh ? '派生了 $subject' : 'forked $subject',
      ),
      'CreateEvent' => (
        LucideIcons.package,
        zh ? '创建了 $subject' : 'created $subject',
      ),
      'FollowRecommendationEvent' => (
        LucideIcons.sparkles,
        zh ? '推荐关注 $subject' : 'Recommended $subject',
      ),
      'RepositoryRecommendationEvent' => (
        LucideIcons.sparkles,
        zh ? '推荐了 $subject' : 'Recommended $subject',
      ),
      _ => (
        LucideIcons.activity,
        zh ? '更新了 $subject' : '${e.actionText} $subject',
      ),
    };
    final secondary = YumehubColors.secondaryText(
      Theme.of(context).brightness == Brightness.dark,
    );
    return FeedFrame(
      byline: InkWell(
        onTap: e.actorLogin.isEmpty
            ? null
            : () => push(ProfilePage(login: e.actorLogin)),
        child: Row(
          children: [
            SizedBox(
              width: 36,
              height: 32,
              child: Stack(
                children: [
                  ClipPath(
                    clipper: const _FeedAvatarCutout(),
                    child: UserAvatar(
                      url: e.actorAvatar,
                      name: e.actorLogin,
                      size: 30,
                    ),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: CircleAvatar(
                      backgroundColor: _activityColor(
                        e.type,
                        Theme.of(context).brightness == Brightness.dark,
                      ),
                      radius: 8,
                      child: Icon(
                        e.type == 'WatchEvent' ? Icons.star : icon,
                        color: Colors.white,
                        size: 11,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    if (e.actorLogin.isNotEmpty)
                      TextSpan(
                        text: '${e.actorLogin} ',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    TextSpan(
                      text: action,
                      style: TextStyle(color: secondary),
                    ),
                  ],
                ),
                style: const TextStyle(
                  fontSize: 14,
                  height: 18 / 14,
                  letterSpacing: -.43,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatRelativeTime(e.createdAt, isZh: zh),
              maxLines: 1,
              style: TextStyle(
                fontSize: 13,
                height: 17 / 13,
                letterSpacing: -.08,
                color: YumehubColors.tertiaryText(
                  Theme.of(context).brightness == Brightness.dark,
                ),
              ),
            ),
          ],
        ),
      ),
      preview: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FeedContent(
            item: item,
            zh: zh,
            selected: selected,
            busy: busy,
            onOpen: open,
            onHeading: () => open(repository: true),
            onToggle: () => toggle(selected != true),
          ),
        ),
      ),
    );
  }
}

class _FeedAvatarCutout extends CustomClipper<Path> {
  const _FeedAvatarCutout();
  @override
  Path getClip(Size size) => Path.combine(
    PathOperation.difference,
    Path()..addRect(Offset.zero & size),
    Path()..addOval(
      Rect.fromCircle(
        center: Offset(size.width - 2, size.height - 6),
        radius: 10.5,
      ),
    ),
  );
  @override
  bool shouldReclip(_FeedAvatarCutout oldClipper) => false;
}
