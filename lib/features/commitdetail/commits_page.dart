import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class CommitsPage extends ConsumerStatefulWidget {
  const CommitsPage({
    super.key,
    required this.owner,
    required this.repo,
    this.branch,
  });

  final String owner;
  final String repo;
  final String? branch;

  @override
  ConsumerState<CommitsPage> createState() => _CommitsPageState();
}

class _CommitsPageState extends ConsumerState<CommitsPage> {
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
          .getCommits(widget.owner, widget.repo, sha: widget.branch);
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
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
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
                                  subtitle:
                                      '${c.authorName} · ${c.shortSha} · ${formatRelativeTime(c.date, isZh: s.isZh)}',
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
      appBar: AppBar(title: Text(widget.sha.substring(0, 7))),
      body: _loading
          ? const LoadingView()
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
                Icon(CupertinoIcons.doc_text,
                    size: 15, color: YumehubColors.secondaryText(isDark)),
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
                          ? YumehubColors.openGreen(isDark)
                              .withValues(alpha: 0.14)
                          : line.startsWith('-')
                              ? YumehubColors.closedRed(isDark)
                                  .withValues(alpha: 0.14)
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
