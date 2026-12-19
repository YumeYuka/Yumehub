import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/core/network/access_error.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/data/api/workspace.dart';
import 'package:yumehub/features/workspaces/branch_picker.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class CommitsPage extends ConsumerStatefulWidget {
  const CommitsPage({
    super.key,
    required this.owner,
    required this.repo,
    this.branch,
    this.path,
  });
  final String owner, repo;
  final String? branch, path;
  @override
  ConsumerState<CommitsPage> createState() => _CommitsPageState();
}

class _CommitsPageState extends ConsumerState<CommitsPage> {
  final branches = <String, BranchResults>{};
  final commits = <CommitItem>[];
  late String branch = widget.branch ?? '';
  int generation = 0, page = 1;
  bool refreshing = false, loading = false, more = true, failed = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool reset = false, bool refresh = false}) async {
    if (!reset && !refresh && (loading || !more)) return;
    refreshing = refresh;
    final requested = reset || refresh ? 1 : page;
    final id = ++generation;
    setState(() {
      loading = true;
      failed = false;
      if (reset) {
        page = 1;
        more = true;
        commits.clear();
      }
    });
    try {
      final items = await ref
          .read(githubClientProvider)
          .getCommits(
            widget.owner,
            widget.repo,
            sha: branch,
            path: widget.path,
            page: requested,
          );
      if (!mounted || id != generation) return;
      if (refresh) commits.clear();
      final seen = commits.map((c) => c.sha).toSet();
      commits.addAll(items.where((c) => seen.add(c.sha)));
      page = requested + 1;
      more = items.length == 30;
    } catch (error) {
      if (id == generation) {
        if (accessLost(error)) {
          commits.clear();
          page = 1;
          more = true;
          branches.clear();
        }
        failed = true;
      }
    } finally {
      if (mounted && id == generation) setState(() => loading = false);
    }
  }

  Future<void> _choose() async {
    final result = await showMoeSheet<String>(
      context,
      BranchPicker(
        owner: widget.owner,
        repo: widget.repo,
        selected: branch,
        cache: branches,
      ),
    );
    if (result != null && mounted && branch != result) {
      branch = result;
      _load(reset: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    ref.listen(authProvider.select((a) => a.session), (_, _) {
      branches.clear();
      _load(reset: true);
    });
    return Scaffold(
      appBar: MoeBar(
        title: branch.isEmpty ? s.commits : branch,
        actions: [
          MoeAction(
            LucideIcons.folderGit2,
            s.isZh ? '切换分支' : 'Switch branch',
            _choose,
          ),
        ],
      ),
      body: commits.isEmpty && !loading
          ? failed
                ? ErrorRetryView(
                    message: s.isZh ? '无法加载提交' : 'Unable to load commits',
                    retryLabel: s.retry,
                    onRetry: _load,
                  )
                : Center(child: Text(s.noData))
          : SkeletonSwap(
              key: ValueKey(branch),
              placeholder: const SkeletonPage(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    spacing: 12,
                    children: [
                      CommitSkeleton(),
                      CommitSkeleton(),
                      CommitSkeleton(),
                      CommitSkeleton(),
                    ],
                  ),
                ),
              ),
              child: commits.isEmpty
                  ? null
                  : MoeRefresh(
                      onRefresh: () => _load(refresh: true),
                      child: NotificationListener<ScrollUpdateNotification>(
                        onNotification: (n) {
                          if (n.metrics.extentAfter < 320 && !failed) _load();
                          return false;
                        },
                        child: ListView.separated(
                          key: PageStorageKey((
                            branch,
                            ref.watch(authProvider.select((a) => a.session)),
                          )),
                          physics: const MoeRefreshPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            12,
                            16,
                            12,
                            24 + MediaQuery.paddingOf(context).bottom,
                          ),
                          itemCount: commits.length + (more || failed ? 1 : 0),
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            if (index == commits.length) {
                              return loading && !refreshing
                                  ? const CommitSkeleton()
                                  : TextButton(
                                      onPressed: loading
                                          ? null
                                          : () => _load(
                                              refresh: failed && refreshing,
                                            ),
                                      child: Text(
                                        failed
                                            ? s.retry
                                            : s.isZh
                                            ? '加载更多'
                                            : 'Load more',
                                      ),
                                    );
                            }
                            return CommitCard(
                              owner: widget.owner,
                              repo: widget.repo,
                              commit: commits[index],
                            );
                          },
                        ),
                      ),
                    ),
            ),
    );
  }
}

class CommitCard extends ConsumerWidget {
  const CommitCard({
    super.key,
    required this.owner,
    required this.repo,
    required this.commit,
  });
  final String owner, repo;
  final CommitItem commit;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zh = ref.watch(appPreferencesProvider).strings.isZh;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final author = commit.authorLogin ?? commit.authorName;
    return Material(
      color: YumehubColors.elevatedBackground(dark),
      borderRadius: BorderRadius.circular(27),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MoePageRoute(
            builder: (_) =>
                CommitDetailPage(owner: owner, repo: repo, sha: commit.sha),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                commit.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  UserAvatar(url: commit.authorAvatar, name: author, size: 24),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  Text(
                    formatRelativeTime(commit.date, isZh: zh),
                    style: TextStyle(
                      fontSize: 13,
                      color: YumehubColors.secondaryText(dark),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CommitDetailPage extends ConsumerStatefulWidget {
  const CommitDetailPage({
    super.key,
    required this.owner,
    required this.repo,
    required this.sha,
  });

  final String owner;
  final String repo;
  final String sha;

  @override
  ConsumerState<CommitDetailPage> createState() => _CommitDetailPageState();
}

class _CommitDetailPageState extends ConsumerState<CommitDetailPage> {
  CommitItem? _commit;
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
      final item = await ref
          .read(githubClientProvider)
          .getCommitDetail(widget.owner, widget.repo, widget.sha);
      if (mounted) {
        setState(() {
          _commit = item;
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
    final c = _commit;

    return Scaffold(
      appBar: MoeBar(
        title: widget.sha.length > 7 ? widget.sha.substring(0, 7) : widget.sha,
      ),
      body: _loading
          ? const SkeletonPage(
              child: Column(
                children: [
                  CardSkeleton(CardShape.comment),
                  CardSkeleton(CardShape.code),
                ],
              ),
            )
          : _error != null
          ? ErrorRetryView(
              message: _error!,
              retryLabel: s.retry,
              onRetry: _load,
            )
          : c == null
          ? EmptyStateView(message: s.noData)
          : ListView(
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
                        c.message,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          UserAvatar(
                            url: c.authorAvatar,
                            name: c.authorName,
                            size: 24,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${c.authorName} · ${formatRelativeTime(c.date, isZh: s.isZh)}',
                            style: TextStyle(
                              fontSize: 13,
                              color: YumehubColors.secondaryText(isDark),
                            ),
                          ),
                        ],
                      ),
                      if (c.additions != null || c.deletions != null) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Text(
                              '+${c.additions ?? 0}',
                              style: TextStyle(
                                color: YumehubColors.openGreen(isDark),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              '-${c.deletions ?? 0}',
                              style: TextStyle(
                                color: YumehubColors.closedRed(isDark),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                for (final f in c.files) DiffFileCard(file: f),
              ],
            ),
    );
  }
}

class DiffFileCard extends StatelessWidget {
  const DiffFileCard({super.key, required this.file});

  final DiffFileItem file;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lines = (file.patch ?? '').split('\n');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: YumehubColors.elevatedBackground(isDark),
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            color: YumehubColors.raisedBackground(isDark),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.doc_text,
                  size: 15,
                  color: YumehubColors.secondaryText(isDark),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    file.filename,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  '+${file.additions} ',
                  style: TextStyle(
                    fontSize: 12,
                    color: YumehubColors.openGreen(isDark),
                  ),
                ),
                Text(
                  '-${file.deletions}',
                  style: TextStyle(
                    fontSize: 12,
                    color: YumehubColors.closedRed(isDark),
                  ),
                ),
              ],
            ),
          ),
          if (file.patch != null && file.patch!.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in lines)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 1.5,
                      ),
                      color: line.startsWith('+')
                          ? YumehubColors.openGreen(
                              isDark,
                            ).withValues(alpha: 0.14)
                          : line.startsWith('-')
                          ? YumehubColors.closedRed(
                              isDark,
                            ).withValues(alpha: 0.14)
                          : null,
                      child: Text(
                        line,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: line.startsWith('@@')
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
