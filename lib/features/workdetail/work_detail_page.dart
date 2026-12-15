import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/commitdetail/commits_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class WorkDetailPage extends ConsumerStatefulWidget {
  const WorkDetailPage({
    super.key,
    required this.owner,
    required this.repo,
    required this.number,
    required this.isPullRequest,
  });

  final String owner;
  final String repo;
  final int number;
  final bool isPullRequest;

  @override
  ConsumerState<WorkDetailPage> createState() => _WorkDetailPageState();
}

class _WorkDetailPageState extends ConsumerState<WorkDetailPage> {
  WorkItem? _item;
  List<WorkComment> _comments = const [];
  bool _loading = true;
  String? _error;
  final _replyCtrl = TextEditingController();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = ref.read(githubClientProvider);
      final res = await Future.wait([
        client.getWorkDetail(
          widget.owner,
          widget.repo,
          widget.number,
          isPullRequest: widget.isPullRequest,
        ),
        client.getWorkComments(widget.owner, widget.repo, widget.number),
      ]);
      if (mounted) {
        setState(() {
          _item = res[0] as WorkItem;
          _comments = res[1] as List<WorkComment>;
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

  Future<void> _sendReply() async {
    final text = _replyCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final comment = await ref.read(githubClientProvider).createComment(
            widget.owner,
            widget.repo,
            widget.number,
            text,
          );
      _replyCtrl.clear();
      if (mounted) {
        setState(() => _comments = [..._comments, comment]);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _toggleState() async {
    final item = _item;
    if (item == null) return;
    final next = item.state == 'open' ? 'closed' : 'open';
    try {
      await ref.read(githubClientProvider).updateIssueState(
            widget.owner,
            widget.repo,
            widget.number,
            next,
          );
      _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final item = _item;

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.repo} #${widget.number}'),
        actions: [
          if (item != null && !item.isMerged)
            TextButton(
              onPressed: _toggleState,
              child: Text(item.state == 'open' ? s.closeIssue : s.reopenIssue),
            ),
        ],
      ),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorRetryView(
                  message: _error!,
                  retryLabel: s.retry,
                  onRetry: _load,
                )
              : item == null
                  ? EmptyStateView(message: s.noData)
                  : Column(
                      children: [
                        Expanded(
                          child: RefreshIndicator(
                            onRefresh: _load,
                            child: ListView(
                              padding: const EdgeInsets.all(16),
                              children: [
                                _buildHeader(item, s, isDark),
                                if (item.isPullRequest) ...[
                                  const SizedBox(height: 12),
                                  YumehubGroupedSection(
                                    margin: EdgeInsets.zero,
                                    children: [
                                      YumehubListRow(
                                        leading: const YumehubIconBadge(
                                          icon: CupertinoIcons.doc_text_search,
                                          color: Color(0xFF007AFF),
                                        ),
                                        title: s.changedFiles,
                                        trailingText: item.changedFiles != null
                                            ? '${item.changedFiles}'
                                            : null,
                                        onTap: () => Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) => PullRequestDiffPage(
                                              owner: widget.owner,
                                              repo: widget.repo,
                                              number: widget.number,
                                            ),
                                          ),
                                        ),
                                      ),
                                      YumehubListRow(
                                        leading: const YumehubIconBadge(
                                          icon: CupertinoIcons.clock_fill,
                                          color: Color(0xFF5856D6),
                                        ),
                                        title: s.commits,
                                        onTap: () => Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                PullRequestCommitsPage(
                                              owner: widget.owner,
                                              repo: widget.repo,
                                              number: widget.number,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                                const SizedBox(height: 16),
                                Text(
                                  '${s.comments} (${_comments.length})',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: YumehubColors.secondaryText(isDark),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                for (final c in _comments)
                                  Container(
                                    margin: const EdgeInsets.only(bottom: 12),
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: YumehubColors.elevatedBackground(
                                        isDark,
                                      ),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            UserAvatar(
                                              url: c.authorAvatar,
                                              name: c.authorLogin,
                                              size: 24,
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              c.authorLogin,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13.5,
                                              ),
                                            ),
                                            const Spacer(),
                                            Text(
                                              formatRelativeTime(
                                                c.createdAt,
                                                isZh: s.isZh,
                                              ),
                                              style: TextStyle(
                                                fontSize: 12,
                                                color:
                                                    YumehubColors.secondaryText(
                                                  isDark,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 10),
                                        YumehubMarkdownView(data: c.body),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        SafeArea(
                          top: false,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                            decoration: BoxDecoration(
                              color: YumehubColors.elevatedBackground(isDark),
                              border: Border(
                                top: BorderSide(
                                  color: YumehubColors.separator(isDark),
                                  width: 0.5,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _replyCtrl,
                                    minLines: 1,
                                    maxLines: 4,
                                    decoration: InputDecoration(
                                      hintText: s.addComment,
                                      border: InputBorder.none,
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: _sending ? null : _sendReply,
                                  icon: _sending
                                      ? const CupertinoActivityIndicator()
                                      : Icon(
                                          CupertinoIcons.arrow_up_circle_fill,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                          size: 28,
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
    );
  }

  Widget _buildHeader(WorkItem item, dynamic s, bool isDark) {
    final badgeColor = item.isMerged
        ? YumehubColors.mergedPurple(isDark)
        : item.state == 'open'
            ? YumehubColors.openGreen(isDark)
            : YumehubColors.closedRed(isDark);
    final stateLabel = item.isMerged
        ? s.merged
        : item.state == 'open'
            ? s.open
            : s.closed;

    return Container(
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
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  stateLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: badgeColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              UserAvatar(
                url: item.authorAvatar,
                name: item.authorLogin,
                size: 22,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${item.authorLogin} · ${formatRelativeTime(item.createdAt, isZh: s.isZh)}',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: YumehubColors.secondaryText(isDark),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            item.title,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
          if (item.headRef != null && item.baseRef != null) ...[
            const SizedBox(height: 8),
            Text(
              '${item.headRef} → ${item.baseRef}',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ],
          if (item.labels.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final l in item.labels)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: Color(int.parse('FF${l.colorHex}', radix: 16))
                          .withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(l.name, style: const TextStyle(fontSize: 11.5)),
                  ),
              ],
            ),
          ],
          if (item.body != null && item.body!.trim().isNotEmpty) ...[
            const SizedBox(height: 14),
            YumehubMarkdownView(data: item.body!),
          ],
        ],
      ),
    );
  }
}

class PullRequestDiffPage extends ConsumerStatefulWidget {
  const PullRequestDiffPage({
    super.key,
    required this.owner,
    required this.repo,
    required this.number,
  });

  final String owner;
  final String repo;
  final int number;

  @override
  ConsumerState<PullRequestDiffPage> createState() =>
      _PullRequestDiffPageState();
}

class _PullRequestDiffPageState extends ConsumerState<PullRequestDiffPage> {
  List<DiffFileItem> _files = const [];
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
          .getPullRequestFiles(widget.owner, widget.repo, widget.number);
      if (mounted) {
        setState(() {
          _files = list;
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
    return Scaffold(
      appBar: AppBar(title: Text(s.changedFiles)),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorRetryView(
                  message: _error!,
                  retryLabel: s.retry,
                  onRetry: _load,
                )
              : _files.isEmpty
                  ? EmptyStateView(message: s.noData)
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        for (final f in _files) DiffFileCard(file: f),
                      ],
                    ),
    );
  }
}

class PullRequestCommitsPage extends ConsumerStatefulWidget {
  const PullRequestCommitsPage({
    super.key,
    required this.owner,
    required this.repo,
    required this.number,
  });

  final String owner;
  final String repo;
  final int number;

  @override
  ConsumerState<PullRequestCommitsPage> createState() =>
      _PullRequestCommitsPageState();
}

class _PullRequestCommitsPageState
    extends ConsumerState<PullRequestCommitsPage> {
  List<CommitItem> _commits = const [];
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
          .getPullRequestCommits(widget.owner, widget.repo, widget.number);
      if (mounted) {
        setState(() {
          _commits = list;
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
    return Scaffold(
      appBar: AppBar(title: Text(s.commits)),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorRetryView(
                  message: _error!,
                  retryLabel: s.retry,
                  onRetry: _load,
                )
              : _commits.isEmpty
                  ? EmptyStateView(message: s.noData)
                  : ListView(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      children: [
                        YumehubGroupedSection(
                          children: [
                            for (final c in _commits)
                              YumehubListRow(
                                leading: UserAvatar(
                                  url: c.authorAvatar,
                                  name: c.authorName,
                                  size: 32,
                                ),
                                title: c.title,
                                subtitle: '${c.authorName} · ${c.shortSha}',
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => CommitDetailPage(
                                      owner: widget.owner,
                                      repo: widget.repo,
                                      sha: c.sha,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
    );
  }
}
