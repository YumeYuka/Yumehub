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

class DiscussionsPage extends ConsumerStatefulWidget {
  const DiscussionsPage({
    super.key,
    required this.owner,
    required this.repo,
  });

  final String owner;
  final String repo;

  @override
  ConsumerState<DiscussionsPage> createState() => _DiscussionsPageState();
}

class _DiscussionsPageState extends ConsumerState<DiscussionsPage> {
  List<DiscussionItem> _items = const [];
  bool _loading = true;
  String? _error;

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
      final list = await ref
          .read(githubClientProvider)
          .getDiscussions(widget.owner, widget.repo);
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

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(title: Text(s.discussions)),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorRetryView(
                  message: _error!,
                  retryLabel: s.retry,
                  onRetry: _load,
                )
              : _items.isEmpty
                  ? EmptyStateView(message: s.noData)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        children: [
                          YumehubGroupedSection(
                            children: [
                              for (final d in _items)
                                YumehubListRow(
                                  leading: YumehubIconBadge(
                                    icon: d.isAnswered
                                        ? CupertinoIcons.checkmark_seal_fill
                                        : CupertinoIcons.chat_bubble_2_fill,
                                    color: d.isAnswered
                                        ? YumehubColors.openGreen(isDark)
                                        : const Color(0xFF5856D6),
                                  ),
                                  title: d.title,
                                  subtitle:
                                      '${d.categoryName} · ${d.authorLogin} · ${formatRelativeTime(d.createdAt, isZh: s.isZh)}',
                                  trailingText: '${d.commentsCount}',
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          DiscussionDetailPage(item: d),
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
      appBar: AppBar(title: Text('#${item.number}')),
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
