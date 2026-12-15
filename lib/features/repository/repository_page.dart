import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/actions/actions_page.dart';
import 'package:yumehub/features/commitdetail/commits_page.dart';
import 'package:yumehub/features/discussiondetail/discussions_page.dart';
import 'package:yumehub/features/profile/profile_page.dart';
import 'package:yumehub/features/releases/releases_page.dart';
import 'package:yumehub/features/repositoryactivity/repo_activity_page.dart';
import 'package:yumehub/features/worklist/work_list_page.dart';
import 'package:yumehub/features/workspaces/workspaces_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class RepositoryPage extends ConsumerStatefulWidget {
  const RepositoryPage({
    super.key,
    required this.owner,
    required this.repo,
  });

  final String owner;
  final String repo;

  @override
  ConsumerState<RepositoryPage> createState() => _RepositoryPageState();
}

class _RepositoryPageState extends ConsumerState<RepositoryPage> {
  RepoItem? _item;
  String? _readme;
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
      final client = ref.read(githubClientProvider);
      final results = await Future.wait([
        client.getRepository(widget.owner, widget.repo),
        client.getReadme(widget.owner, widget.repo),
      ]);
      if (mounted) {
        setState(() {
          _item = results[0] as RepoItem;
          _readme = results[1] as String?;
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

  Future<void> _toggleStar() async {
    final item = _item;
    if (item == null) return;
    final next = !item.viewerHasStarred;
    setState(() {
      _item = item.copyWith(
        viewerHasStarred: next,
        stars: item.stars + (next ? 1 : -1),
      );
    });
    try {
      await ref
          .read(githubClientProvider)
          .setStarred(widget.owner, widget.repo, next);
    } catch (_) {
      if (mounted) setState(() => _item = item);
    }
  }

  Future<void> _forkRepo() async {
    try {
      final forked = await ref
          .read(githubClientProvider)
          .forkRepository(widget.owner, widget.repo);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Forked → ${forked.fullName}')),
        );
      }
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
    final prefs = ref.watch(appPreferencesProvider);
    final s = prefs.strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fullName = '${widget.owner}/${widget.repo}';
    final isFav = prefs.favorites.contains(fullName);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.repo),
        actions: [
          IconButton(
            icon: Icon(
              isFav ? CupertinoIcons.bookmark_fill : CupertinoIcons.bookmark,
            ),
            onPressed: () =>
                ref.read(appPreferencesProvider.notifier).toggleFavorite(fullName),
          ),
          IconButton(
            icon: const Icon(CupertinoIcons.compass),
            onPressed: () => launchUrl(
              Uri.parse('https://github.com/$fullName'),
              mode: LaunchMode.externalApplication,
            ),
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
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.only(top: 8, bottom: 40),
                    children: [
                      if (_item != null) ...[
                        _buildHeaderCard(context, _item!, s, isDark),
                        const SizedBox(height: 16),
                        YumehubGroupedSection(
                          children: [
                            YumehubListRow(
                              leading: const YumehubIconBadge(
                                icon: CupertinoIcons.folder_fill,
                                color: Color(0xFF007AFF),
                              ),
                              title: s.files,
                              trailingText: _item!.defaultBranch,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => WorkspacesPage(
                                    owner: widget.owner,
                                    repo: widget.repo,
                                    defaultBranch: _item!.defaultBranch,
                                  ),
                                ),
                              ),
                            ),
                            YumehubListRow(
                              leading: YumehubIconBadge(
                                icon: CupertinoIcons.smallcircle_circle,
                                color: YumehubColors.openGreen(isDark),
                              ),
                              title: s.issues,
                              trailingText: '${_item!.openIssues}',
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => WorkListPage(
                                    owner: widget.owner,
                                    repo: widget.repo,
                                    isPullRequest: false,
                                  ),
                                ),
                              ),
                            ),
                            YumehubListRow(
                              leading: YumehubIconBadge(
                                icon: CupertinoIcons.arrow_branch,
                                color: YumehubColors.mergedPurple(isDark),
                              ),
                              title: s.pullRequests,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => WorkListPage(
                                    owner: widget.owner,
                                    repo: widget.repo,
                                    isPullRequest: true,
                                  ),
                                ),
                              ),
                            ),
                            YumehubListRow(
                              leading: const YumehubIconBadge(
                                icon: CupertinoIcons.chat_bubble_2_fill,
                                color: Color(0xFF5856D6),
                              ),
                              title: s.discussions,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => DiscussionsPage(
                                    owner: widget.owner,
                                    repo: widget.repo,
                                  ),
                                ),
                              ),
                            ),
                            YumehubListRow(
                              leading: const YumehubIconBadge(
                                icon: CupertinoIcons.tag_fill,
                                color: Color(0xFFFF9500),
                              ),
                              title: s.releases,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ReleasesPage(
                                    owner: widget.owner,
                                    repo: widget.repo,
                                  ),
                                ),
                              ),
                            ),
                            YumehubListRow(
                              leading: const YumehubIconBadge(
                                icon: CupertinoIcons.play_circle_fill,
                                color: Color(0xFF30D158),
                              ),
                              title: s.actions,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ActionsPage(
                                    owner: widget.owner,
                                    repo: widget.repo,
                                  ),
                                ),
                              ),
                            ),
                            YumehubListRow(
                              leading: const YumehubIconBadge(
                                icon: CupertinoIcons.clock_fill,
                                color: Color(0xFF64D2FF),
                              ),
                              title: s.commits,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => CommitsPage(
                                    owner: widget.owner,
                                    repo: widget.repo,
                                    branch: _item!.defaultBranch,
                                  ),
                                ),
                              ),
                            ),
                            YumehubListRow(
                              leading: const YumehubIconBadge(
                                icon: CupertinoIcons.waveform_path,
                                color: Color(0xFFFF375F),
                              ),
                              title: s.activity,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => RepoActivityPage(
                                    owner: widget.owner,
                                    repo: widget.repo,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (_readme != null && _readme!.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: YumehubColors.elevatedBackground(isDark),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s.readme,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: YumehubColors.secondaryText(isDark),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                YumehubMarkdownView(data: _readme!),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
    );
  }

  Widget _buildHeaderCard(
    BuildContext context,
    RepoItem item,
    dynamic s,
    bool isDark,
  ) {
    final secondary = YumehubColors.secondaryText(isDark);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: YumehubColors.elevatedBackground(isDark),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ProfilePage(login: item.owner),
                ),
              ),
              child: Row(
                children: [
                  UserAvatar(
                    url: item.ownerAvatar,
                    name: item.owner,
                    size: 28,
                    radius: 7,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    item.owner,
                    style: TextStyle(fontSize: 14, color: secondary),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              item.name,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            if (item.description != null && item.description!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                item.description!,
                style: TextStyle(fontSize: 14, color: secondary, height: 1.4),
              ),
            ],
            if (item.topics.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in item.topics.take(8))
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        t,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _toggleStar,
                    icon: Icon(
                      item.viewerHasStarred
                          ? CupertinoIcons.star_fill
                          : CupertinoIcons.star,
                      size: 16,
                      color: item.viewerHasStarred
                          ? const Color(0xFFFF9500)
                          : null,
                    ),
                    label: Text(
                      '${item.viewerHasStarred ? s.unstar : s.star} (${formatCompactCount(item.stars)})',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _forkRepo,
                    icon: const Icon(CupertinoIcons.arrow_branch, size: 16),
                    label: Text('${s.fork} (${formatCompactCount(item.forks)})'),
                  ),
                ),
              ],
            ),
            if (item.licenseName != null || item.language != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  if (item.language != null) ...[
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: languageColorFor(item.language),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      item.language!,
                      style: TextStyle(fontSize: 12.5, color: secondary),
                    ),
                    const SizedBox(width: 14),
                  ],
                  if (item.licenseName != null) ...[
                    Icon(CupertinoIcons.doc_text, size: 13, color: secondary),
                    const SizedBox(width: 4),
                    Text(
                      item.licenseName!,
                      style: TextStyle(fontSize: 12.5, color: secondary),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
