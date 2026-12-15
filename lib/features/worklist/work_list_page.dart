import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/workdetail/work_detail_page.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class WorkListPage extends ConsumerStatefulWidget {
  const WorkListPage({
    super.key,
    required this.owner,
    required this.repo,
    required this.isPullRequest,
  });

  final String owner;
  final String repo;
  final bool isPullRequest;

  @override
  ConsumerState<WorkListPage> createState() => _WorkListPageState();
}

class _WorkListPageState extends ConsumerState<WorkListPage> {
  String _state = 'open';
  List<WorkItem> _items = const [];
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
      final list = await ref.read(githubClientProvider).getRepoWorks(
            widget.owner,
            widget.repo,
            isPullRequest: widget.isPullRequest,
            state: _state,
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

  void _showNewIssueSheet() {
    final s = ref.read(appPreferencesProvider).strings;
    final titleCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.newIssue,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: titleCtrl,
              decoration: InputDecoration(
                hintText: s.isZh ? '标题' : 'Title',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: bodyCtrl,
              maxLines: 4,
              decoration: InputDecoration(
                hintText: s.isZh ? '描述（支持 Markdown）' : 'Description (Markdown)',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () async {
                  if (titleCtrl.text.trim().isEmpty) return;
                  Navigator.pop(ctx);
                  await ref.read(githubClientProvider).createIssue(
                        widget.owner,
                        widget.repo,
                        titleCtrl.text.trim(),
                        bodyCtrl.text.trim(),
                      );
                  _load();
                },
                child: Text(s.submit),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isPullRequest ? s.pullRequests : s.issues),
        actions: [
          if (!widget.isPullRequest)
            IconButton(
              icon: const Icon(CupertinoIcons.plus),
              onPressed: _showNewIssueSheet,
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Row(
              children: [
                ChoiceChip(
                  label: Text(s.open),
                  selected: _state == 'open',
                  onSelected: (_) {
                    setState(() => _state = 'open');
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(s.closed),
                  selected: _state == 'closed',
                  onSelected: (_) {
                    setState(() => _state = 'closed');
                    _load();
                  },
                ),
              ],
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
                        ? EmptyStateView(message: s.noData)
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView(
                              padding: const EdgeInsets.only(bottom: 24),
                              children: [
                                YumehubGroupedSection(
                                  children: [
                                    for (final w in _items)
                                      YumehubListRow(
                                        leading: YumehubIconBadge(
                                          icon: w.isPullRequest
                                              ? CupertinoIcons.arrow_branch
                                              : CupertinoIcons.smallcircle_circle,
                                          color: w.isMerged
                                              ? YumehubColors.mergedPurple(isDark)
                                              : w.state == 'open'
                                                  ? YumehubColors.openGreen(isDark)
                                                  : YumehubColors.closedRed(isDark),
                                        ),
                                        title: w.title,
                                        subtitle:
                                            '#${w.number} · ${w.authorLogin} · ${formatRelativeTime(w.createdAt, isZh: s.isZh)}',
                                        trailingText: w.commentsCount > 0
                                            ? '${w.commentsCount}'
                                            : null,
                                        onTap: () => Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) => WorkDetailPage(
                                              owner: widget.owner,
                                              repo: widget.repo,
                                              number: w.number,
                                              isPullRequest: w.isPullRequest,
                                            ),
                                          ),
                                        ),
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
