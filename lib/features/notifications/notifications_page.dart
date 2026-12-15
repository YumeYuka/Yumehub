import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/repository/repository_page.dart';
import 'package:yumehub/features/workdetail/work_detail_page.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage>
    with AutomaticKeepAliveClientMixin {
  int _filterIndex = 0; // 0: unread, 1: participating, 2: all
  List<NotificationItem> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ref.read(githubClientProvider).getNotifications(
            all: _filterIndex == 2,
            participating: _filterIndex == 1,
          );
      if (mounted) {
        setState(() {
          _items = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _markAllRead() async {
    try {
      await ref.read(githubClientProvider).markAllNotificationsRead();
      if (mounted) {
        setState(() {
          _items = _items.map((e) => e.copyWith(unread: false)).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _openItem(NotificationItem item) async {
    if (item.unread) {
      ref.read(githubClientProvider).markNotificationRead(item.id).catchError((_) {});
      setState(() {
        _items = _items
            .map((e) => e.id == item.id ? e.copyWith(unread: false) : e)
            .toList();
      });
    }
    final parts = item.repoFullName.split('/');
    if (parts.length != 2) return;
    final num = item.issueNumber;
    if ((item.type == 'Issue' || item.type == 'PullRequest') && num != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => WorkDetailPage(
            owner: parts[0],
            repo: parts[1],
            number: num,
            isPullRequest: item.type == 'PullRequest',
          ),
        ),
      );
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RepositoryPage(owner: parts[0], repo: parts[1]),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = ref.watch(appPreferencesProvider).strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: Text(
          s.tabNotifications,
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: s.markAllRead,
            icon: const Icon(CupertinoIcons.checkmark_alt_circle),
            onPressed: _markAllRead,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<int>(
                groupValue: _filterIndex,
                children: {
                  0: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(s.unread),
                  ),
                  1: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(s.participating),
                  ),
                  2: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(s.all),
                  ),
                },
                onValueChanged: (v) {
                  if (v != null) {
                    setState(() => _filterIndex = v);
                    _load();
                  }
                },
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const LoadingView()
                : _error != null
                    ? ErrorRetryView(
                        message: _error!,
                        retryLabel: s.retry,
                        onRetry: _load,
                      )
                    : _items.isEmpty
                        ? EmptyStateView(
                            message: s.noData,
                            icon: CupertinoIcons.bell_slash,
                          )
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView(
                              padding: const EdgeInsets.only(bottom: 110),
                              children: [
                                YumehubGroupedSection(
                                  children: [
                                    for (final item in _items)
                                      YumehubListRow(
                                        leading: Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            YumehubIconBadge(
                                              icon: item.type == 'PullRequest'
                                                  ? CupertinoIcons.arrow_branch
                                                  : item.type == 'Release'
                                                      ? CupertinoIcons.tag_fill
                                                      : CupertinoIcons
                                                          .smallcircle_circle,
                                              color: item.type == 'PullRequest'
                                                  ? YumehubColors.mergedPurple(
                                                      isDark,
                                                    )
                                                  : YumehubColors.openGreen(
                                                      isDark,
                                                    ),
                                            ),
                                            if (item.unread)
                                              Positioned(
                                                right: -2,
                                                top: -2,
                                                child: Container(
                                                  width: 9,
                                                  height: 9,
                                                  decoration: BoxDecoration(
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .primary,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        title: item.title,
                                        subtitle:
                                            '${item.repoFullName} · ${formatRelativeTime(item.updatedAt, isZh: s.isZh)}',
                                        onTap: () => _openItem(item),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}
