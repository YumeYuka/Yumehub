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
  bool loading = false, failed = false, searching = false;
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
    } catch (_) {
      if (mounted && id == request) {
        setState(() {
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
          rows[i] = item.copyWith(unread: action == ThreadAction.unread);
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

  void threadActions(NotificationItem item, bool zh) {
    final done = folder == InboxFolder.done;
    showCupertinoModalPopup<void>(
      context: context,
      builder: (c) => CupertinoActionSheet(
        title: Text(item.title),
        message: Text(item.repoFullName),
        actions: [
          if (item.unread || item.graph)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(c);
                mutate(
                  item,
                  item.unread ? ThreadAction.read : ThreadAction.unread,
                );
              },
              child: Text(
                item.unread
                    ? (zh ? '标为已读' : 'Mark as read')
                    : (zh ? '标为未读' : 'Mark as unread'),
              ),
            ),
          if (item.graph)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(c);
                mutate(item, done ? ThreadAction.undone : ThreadAction.done);
              },
              child: Text(
                done
                    ? (zh ? '移入收件箱' : 'Move to inbox')
                    : (zh ? '标为完成' : 'Mark as done'),
              ),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(c),
          child: Text(zh ? '取消' : 'Cancel'),
        ),
      ),
    );
  }

  Future<void> filters(bool zh) async {
    var repo = repository, why = reason;
    final ok = await showMoePanel<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => SafeArea(
          child: FractionallySizedBox(
            heightFactor: .61,
            child: ListView(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    MoeAction(
                      LucideIcons.x,
                      zh ? '关闭' : 'Close',
                      () => Navigator.pop(ctx),
                    ),
                    Text(
                      zh ? '筛选通知' : 'Filter notifications',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                    ),
                    MoeAction(
                      LucideIcons.check,
                      zh ? '确认' : 'Confirm',
                      () => Navigator.pop(ctx, true),
                    ),
                  ],
                ),
                for (final byRepo in [true, false])
                  YumehubGroupedSection(
                    header: byRepo
                        ? (zh ? '仓库' : 'Repository')
                        : (zh ? '通知原因' : 'Reason'),
                    children: [
                      for (final value in <String?>[
                        null,
                        ...byRepo ? repos : reasons,
                      ])
                        YumehubListRow(
                          title: value == null
                              ? (zh ? '全部' : 'All')
                              : byRepo
                              ? value
                              : reasonTitle(value, zh),
                          trailing: value == (byRepo ? repo : why)
                              ? const Icon(LucideIcons.check)
                              : null,
                          showChevron: false,
                          onTap: () => update(() {
                            if (byRepo) {
                              repo = value;
                            } else {
                              why = value;
                            }
                          }),
                        ),
                    ],
                  ),
                TextButton(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await markAll();
                  },
                  child: Text(zh ? '全部标为已读' : 'Mark all as read'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok == true && mounted) {
      repository = repo;
      reason = why;
      await load(reset: true);
    }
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
            SliverList.builder(
              itemCount: visible.length,
              itemBuilder: (context, i) {
                final item = visible[i];
                return _NotificationCard(
                  item,
                  zh: zh,
                  onTap: () => open(item),
                  onHold: () => threadActions(item, zh),
                );
              },
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: loading
                    ? const LoadingView()
                    : failed
                    ? ErrorRetryView(
                        message: s.loadFailed,
                        retryLabel: s.retry,
                        onRetry: load,
                      )
                    : cursor != null
                    ? TextButton(
                        onPressed: () => load(more: true),
                        child: Text(zh ? '加载更多通知' : 'Load more notifications'),
                      )
                    : visible.isEmpty
                    ? SceneMessage(
                        query.isNotEmpty
                            ? EmptyScene.search
                            : folder == InboxFolder.done
                            ? EmptyScene.done
                            : EmptyScene.inbox,
                        zh ? '暂无通知' : 'No notifications',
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

String reasonTitle(String value, bool zh) => zh
    ? const {
            'mention': '提到了你',
            'team_mention': '提到了团队',
            'review_requested': '请求评审',
            'assign': '被指派',
            'comment': '有新评论',
            'author': '你创建的',
            'subscribed': '已订阅',
            'state_change': '状态变更',
            'ci_activity': 'CI 活动',
            'security_alert': '安全警报',
            'invitation': '收到邀请',
            'manual': '手动订阅',
          }[value] ??
          value
    : value.replaceAll('_', ' ');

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
    return YumehubGroupedSection(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: [
        GestureDetector(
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
                              number == null
                                  ? repository
                                  : '$repository #$number',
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
                      if (item.avatar != null ||
                          item.preview?.isNotEmpty == true)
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
        ),
      ],
    );
  }
}
