import 'package:yumehub/core/network/access_error.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_selection_sheet.dart';
import 'notification_sheet.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:yumehub/ui/widgets/empty_scene.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/data/api/inbox.dart';
import 'package:yumehub/features/actions/actions_page.dart';
import 'package:yumehub/features/releases/releases_page.dart';
import 'package:yumehub/features/commitdetail/commits_page.dart';
import 'package:yumehub/features/repository/repository_page.dart';
import 'package:yumehub/features/workdetail/work_detail_page.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/moe_segmented.dart';
import 'package:yumehub/ui/widgets/moe_search_toolbar.dart';
import 'package:yumehub/ui/widgets/workflow_status.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});
  @override
  ConsumerState<NotificationsPage> createState() => NotificationsPageState();
}

class NotificationsPageState extends ConsumerState<NotificationsPage>
    with AutomaticKeepAliveClientMixin {
  InboxFolder folder = InboxFolder.inbox;
  String? cursor, repository, reason;
  final rows = <NotificationItem>[];
  final repos = <String>{}, reasons = <String>{}, pending = <String>{};
  int request = 0;
  bool appending = false, loading = false, failed = false, searching = false;
  final searchInput = TextEditingController();
  final searchFocus = FocusNode();
  String get query => searchInput.text.trim();

  bool closeSearch() {
    if (!searching) return false;
    searchFocus.unfocus();
    setState(() => searching = false);
    return true;
  }

  @override
  void dispose() {
    searchFocus.dispose();
    searchInput.dispose();
    super.dispose();
  }

  @override
  bool get wantKeepAlive => true;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool more = false, bool reset = false}) async {
    final id = ++request;
    setState(() {
      loading = true;
      appending = more;
      failed = false;
      if (reset) {
        rows.clear();
        cursor = null;
      }
    });
    try {
      final result = await ref
          .read(githubClientProvider)
          .inbox(folder, cursor: more ? cursor : null, repository: repository);
      if (!mounted || id != request) return;
      setState(() {
        if (!more) rows.clear();
        final keys = rows.map((n) => n.id).toSet();
        for (final n in result.items) {
          if (keys.add(n.id)) rows.add(n);
          if (n.repoFullName.isNotEmpty) repos.add(n.repoFullName);
          if (n.reason.isNotEmpty) reasons.add(n.reason);
        }
        cursor = result.cursor;
        loading = false;
      });
    } catch (error) {
      if (mounted && id == request) {
        setState(() {
          if (accessLost(error)) {
            rows.clear();
            repos.clear();
            reasons.clear();
            cursor = null;
            appending = false;
          }
          failed = true;
          loading = false;
        });
      }
    }
  }

  Future<void> mutate(NotificationItem item, ThreadAction action) async {
    if (!pending.add(item.id)) return;
    try {
      await ref.read(githubClientProvider).updateThread(item, action);
      if (!mounted) return;
      setState(() {
        final i = rows.indexWhere((n) => n.id == item.id);
        if (i < 0) return;
        if (action == ThreadAction.done ||
            action == ThreadAction.undone ||
            action == ThreadAction.read && folder == InboxFolder.unread) {
          rows.removeAt(i);
        } else {
          rows[i] = rows[i].copyWith(unread: action == ThreadAction.unread);
        }
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ref.read(appPreferencesProvider).strings.isZh
                  ? '通知更新失败，请重试'
                  : 'Unable to update notification',
            ),
          ),
        );
      }
    } finally {
      pending.remove(item.id);
    }
  }

  void open(NotificationItem item) {
    final parts = item.repoFullName.split('/');
    final uri = Uri.tryParse(item.url ?? '');
    final number = item.issueNumber;
    if (item.unread) mutate(item, ThreadAction.read);
    if (parts.length != 2) {
      if (uri?.scheme == 'https' && uri?.host == 'github.com') launchUrl(uri!);
      return;
    }
    final owner = parts.first, repo = parts.last;
    final Widget target = switch (item.type) {
      'Issue' || 'PullRequest' when number != null => WorkDetailPage(
        owner: owner,
        repo: repo,
        number: number,
        title: item.title,
        isPullRequest: item.type == 'PullRequest',
      ),
      'CheckSuite' || 'WorkflowRun' => ActionsPage(owner: owner, repo: repo),
      'Release' => ReleasesPage(owner: owner, repo: repo),
      'Commit' when uri != null && uri.pathSegments.isNotEmpty =>
        CommitDetailPage(owner: owner, repo: repo, sha: uri.pathSegments.last),
      _ => RepositoryPage(owner: owner, repo: repo),
    };
    Navigator.push(context, MoePageRoute(builder: (_) => target));
  }

  Future<void> threadActions(NotificationItem item) async {
    final session = ref.read(authProvider).session;
    final currentFolder = folder;
    final action = await showMoePanel<ThreadAction>(
      context: context,
      builder: (_) => NotificationSheet(
        item,
        done: currentFolder == InboxFolder.done,
        pending: pending.contains(item.id),
      ),
    );
    if (!mounted ||
        action == null ||
        currentFolder != folder ||
        session != ref.read(authProvider).session) {
      return;
    }
    await mutate(item, action);
  }

  Future<void> filters(bool zh) async {
    final s = ref.read(appPreferencesProvider).strings;
    final session = ref.read(authProvider).session;
    var repo = repository, why = reason;
    final ok = await showMoePanel<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => MoeSelectionSheet(
          title: zh ? '筛选通知' : 'Filter notifications',
          closeLabel: s.cancel,
          saveLabel: s.confirm,
          onSave: () => Navigator.pop(ctx, true),
          sections: (term) {
            final groups = <Widget>[];
            for (final byRepo in [true, false]) {
              final options = <String?, String>{
                null: byRepo
                    ? (zh ? '全部仓库' : 'All repositories')
                    : (zh ? '全部原因' : 'All reasons'),
                if (byRepo)
                  for (final value in repos) value: value
                else
                  for (final value in {..._reasons.keys, ...reasons})
                    value: reasonTitle(value, zh),
              };
              final matches = options.entries.where(
                (e) => e.value.toLowerCase().contains(term),
              );
              if (matches.isEmpty) continue;
              groups.add(
                YumehubGroupedSection(
                  dividerIndent: 20,
                  header: byRepo
                      ? (zh ? '仓库' : 'Repository')
                      : (zh ? '通知原因' : 'Reason'),
                  children: [
                    for (final entry in matches)
                      MoeChoiceRow(
                        entry.value,
                        selected: entry.key == (byRepo ? repo : why),
                        onTap: () => update(() {
                          if (byRepo) {
                            repo = entry.key;
                          } else {
                            why = entry.key;
                          }
                        }),
                      ),
                  ],
                ),
              );
            }
            if (term.isEmpty) {
              groups.add(
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(s.markAllRead),
                ),
              );
            }
            return groups;
          },
        ),
      ),
    );
    if (!mounted || session != ref.read(authProvider).session || ok == null) {
      return;
    }
    if (!ok) return markAll();
    final reload = repository != repo;
    setState(() {
      repository = repo;
      reason = why;
    });
    if (reload) await load(reset: true);
  }

  Future<void> markAll() async {
    final s = ref.read(appPreferencesProvider).strings;
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (c) => CupertinoAlertDialog(
        title: Text(s.markAllRead),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(c, false),
            child: Text(s.cancel),
          ),
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(c, true),
            child: Text(s.confirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(githubClientProvider).markAllNotificationsRead();
      if (mounted) await load();
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = ref.watch(appPreferencesProvider).strings;
    final zh = s.isZh;
    final term = query.toLowerCase();
    final visible = rows
        .where(
          (n) =>
              (reason == null || n.reason == reason) &&
              (term.isEmpty ||
                  n.repoFullName.toLowerCase().contains(term) ||
                  n.title.toLowerCase().contains(term)),
        )
        .toList();
    return Stack(
      children: [
        MoeRootPage(
          title: s.tabNotifications,
          gap: 6,
          onRefresh: load,
          onSearch: () {
            if (searching) {
              searchFocus.requestFocus();
            } else {
              setState(() => searching = true);
            }
          },
          action: MoeAction(
            LucideIcons.listFilter,
            zh ? '筛选通知' : 'Filter notifications',
            () => filters(zh),
          ),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: MoeSegmented<InboxFolder>(
                  height: 36,
                  selected: folder,
                  items: {
                    InboxFolder.inbox: s.inbox,
                    InboxFolder.unread: s.unread,
                    InboxFolder.done: zh ? '已完成' : 'Done',
                  },
                  onSelected: (v) {
                    if (v == folder) return;
                    folder = v;
                    load(reset: true);
                  },
                ),
              ),
            ),
            SkeletonSliver.cards(
              key: ValueKey((folder, repository, reason, query)),
              ids: [for (final item in visible) item.id],
              loading: loading && (appending || rows.isEmpty),
              appending: appending,
              shape: CardShape.notification,
              itemBuilder: (context, i) {
                final item = visible[i];
                return _NotificationCard(
                  item,
                  zh: zh,
                  onTap: () => open(item),
                  onHold: () => threadActions(item),
                );
              },
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: loading
                    ? const SizedBox.shrink()
                    : failed
                    ? ErrorRetryView(
                        message: s.loadFailed,
                        retryLabel: s.retry,
                        onRetry: () => load(more: appending),
                      )
                    : cursor != null
                    ? TextButton(
                        onPressed: () => load(more: true),
                        child: Text(zh ? '加载更多通知' : 'Load more notifications'),
                      )
                    : visible.isEmpty
                    ? SceneMessage(
                        query.isNotEmpty || reason != null
                            ? EmptyScene.search
                            : folder == InboxFolder.done
                            ? EmptyScene.done
                            : EmptyScene.inbox,
                        query.isNotEmpty || reason != null
                            ? (zh
                                  ? '已加载通知中没有匹配项'
                                  : 'No matching notifications loaded')
                            : (zh ? '暂无通知' : 'No notifications'),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
            if (searching)
              const SliverToBoxAdapter(child: SizedBox(height: 68)),
          ],
        ),
        if (searching)
          Positioned(
            left: 8,
            right: 8,
            // The shell resizes for the IME. Leave the bottom tabs reachable.
            bottom: MediaQuery.paddingOf(context).bottom + 58 + 8 + 12,
            child: MoeSearchToolbar(
              input: searchInput,
              focusNode: searchFocus,
              placeholder: s.search,
              closeLabel: s.close,
              onClose: closeSearch,
              onChanged: (_) => setState(() {}),
            ),
          ),
      ],
    );
  }
}

const _reasons = {
  'mention': ('提到了你', 'Mentioned you'),
  'team_mention': ('提到了团队', 'Mentioned your team'),
  'review_requested': ('请求评审', 'Review requested'),
  'assign': ('被指派', 'Assigned'),
  'comment': ('有新评论', 'Commented'),
  'author': ('你创建的', 'Created by you'),
  'subscribed': ('已订阅', 'Subscribed'),
  'state_change': ('状态变更', 'State changed'),
  'ci_activity': ('CI 活动', 'CI activity'),
  'approval_requested': ('请求批准部署', 'Deployment approval requested'),
  'security_alert': ('安全警报', 'Security alert'),
  'invitation': ('收到邀请', 'Invitation'),
  'manual': ('手动订阅', 'Manually subscribed'),
};
String reasonTitle(String value, bool zh) {
  final label = _reasons[value];
  return label == null
      ? value.replaceAll('_', ' ')
      : zh
      ? label.$1
      : label.$2;
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard(
    this.item, {
    required this.zh,
    required this.onTap,
    required this.onHold,
  });
  final NotificationItem item;
  final bool zh;
  final VoidCallback onTap, onHold;
  Widget status(bool dark) {
    const size = 23.0;
    if (item.type == 'WorkflowRun' || item.type == 'CheckSuite') {
      return WorkflowStatusIcon(item.status, size: size);
    }
    final state = item.status?.toUpperCase();
    final closed = state == 'CLOSED';
    final merged = item.type == 'PullRequest' && state == 'MERGED';
    final completed =
        item.type == 'Issue' && closed && item.stateReason == 'COMPLETED';
    final icon = switch (item.type) {
      'PullRequest' when merged => LucideIcons.gitMerge,
      'PullRequest' when closed => LucideIcons.gitPullRequestClosed,
      'PullRequest' when item.draft => LucideIcons.gitPullRequestDraft,
      'PullRequest' => LucideIcons.gitPullRequest,
      'Issue' when completed => LucideIcons.circleCheck,
      'Issue' when closed => LucideIcons.circleSlash,
      'Issue' => LucideIcons.circleDot,
      'Release' => LucideIcons.tag,
      'Discussion' => LucideIcons.messageSquare,
      'Commit' => LucideIcons.gitCommitHorizontal,
      'Gist' => LucideIcons.code,
      'RepositoryInvitation' ||
      'MemberFeatureRequestNotification' => LucideIcons.userPlus,
      'RepositoryVulnerabilityAlert' ||
      'RepositoryAdvisory' ||
      'RepositoryDependabotAlertsThread' ||
      'SecurityAdvisory' => LucideIcons.shieldAlert,
      _ => LucideIcons.bell,
    };
    final color = switch (item.type) {
      _ when merged || completed => YumehubColors.mergedPurple(dark),
      'PullRequest' when closed => YumehubColors.closedRed(dark),
      _ when closed || item.draft => YumehubColors.draftGray(dark),
      'PullRequest' ||
      'Issue' when state == 'OPEN' => YumehubColors.openGreen(dark),
      _ => YumehubColors.secondaryText(dark),
    };
    return Icon(icon, size: size, color: color);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final style = TextStyle(
      color: YumehubColors.secondaryText(dark),
      fontSize: 13,
      height: 18 / 13,
      letterSpacing: -.08,
    );
    final titleHeight = MediaQuery.textScalerOf(context).scale(22);
    final slot = titleHeight.clamp(23.0, double.infinity);
    final number = item.type == 'PullRequest' || item.type == 'Issue'
        ? item.issueNumber
        : null;
    final repository = item.repoFullName.isEmpty
        ? (zh ? '仓库' : 'Repository')
        : item.repoFullName;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      // Finish the source gesture before the modal takes over the pointer.
      onLongPressUp: onHold,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
              children: [
                SizedBox.square(
                  dimension: slot,
                  child: Center(child: status(dark)),
                ),
                if (item.unread)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Semantics(
                      label: zh ? '未读' : 'Unread',
                      child: CircleAvatar(
                        radius: 5,
                        backgroundColor: YumehubColors.activityAccent(dark),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(height: (slot - titleHeight) / 2),
                  Text(
                    item.title.trim().isEmpty
                        ? (zh ? '无标题通知' : 'Untitled notification')
                        : item.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w500,
                      fontSize: 16,
                      height: 22 / 16,
                      letterSpacing: -.43,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          number == null ? repository : '$repository #$number',
                          style: style,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (item.updatedAt != null) ...[
                        const SizedBox(width: 8),
                        Text(
                          formatRelativeTime(item.updatedAt, isZh: zh),
                          style: style,
                        ),
                      ],
                    ],
                  ),
                  if (item.avatar != null || item.preview?.isNotEmpty == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Row(
                        children: [
                          if (item.avatar != null) ...[
                            UserAvatar(url: item.avatar, size: 16),
                            const SizedBox(width: 6),
                          ],
                          if (item.preview?.isNotEmpty == true)
                            Expanded(
                              child: Text(
                                item.preview!,
                                style: style,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
