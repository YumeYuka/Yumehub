import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/repository/repository_page.dart';
import 'package:yumehub/features/search/search_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class ExplorePage extends ConsumerStatefulWidget {
  const ExplorePage({super.key});

  @override
  ConsumerState<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends ConsumerState<ExplorePage>
    with AutomaticKeepAliveClientMixin {
  List<FeedEventItem> _events = const [];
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
    final login = ref.read(authProvider).activeLogin;
    if (login == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final events =
          await ref.read(githubClientProvider).getReceivedEvents(login);
      if (mounted) {
        setState(() {
          _events = events;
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
    super.build(context);
    final s = ref.watch(appPreferencesProvider).strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: Text(
          s.tabExplore,
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: const Icon(CupertinoIcons.search),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SearchPage()),
            ),
          ),
          IconButton(
            icon: const Icon(CupertinoIcons.line_horizontal_3_decrease),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const TrendingPage()),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(top: 10, bottom: 110),
          children: [
            YumehubGroupedSection(
              header: s.discover,
              children: [
                YumehubListRow(
                  leading: const YumehubIconBadge(
                    icon: CupertinoIcons.flame_fill,
                    color: Color(0xFFBF5AF2),
                  ),
                  title: s.trending,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const TrendingPage()),
                  ),
                ),
                YumehubListRow(
                  leading: const YumehubIconBadge(
                    icon: CupertinoIcons.square_grid_2x2_fill,
                    color: Color(0xFFFF375F),
                  ),
                  title: s.isZh ? '精选' : 'Featured',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const TrendingPage(featured: true),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: LoadingView(),
              )
            else if (_error != null)
              ErrorRetryView(
                message: _error!,
                retryLabel: s.retry,
                onRetry: _load,
              )
            else if (_events.isEmpty)
              EmptyStateView(
                message: s.isZh ? '暂无动态' : 'No activity yet',
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    for (final ev in _events)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: YumehubColors.elevatedBackground(isDark),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            final parts = ev.repoName.split('/');
                            if (parts.length == 2) {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => RepositoryPage(
                                    owner: parts[0],
                                    repo: parts[1],
                                  ),
                                ),
                              );
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                UserAvatar(
                                  url: ev.actorAvatar,
                                  name: ev.actorLogin,
                                  size: 36,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text.rich(
                                        TextSpan(
                                          children: [
                                            TextSpan(
                                              text: ev.actorLogin,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            TextSpan(
                                              text: ' ${ev.actionText} ',
                                              style: TextStyle(
                                                color:
                                                    YumehubColors.secondaryText(
                                                  isDark,
                                                ),
                                              ),
                                            ),
                                            TextSpan(
                                              text: ev.repoName,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                        style: const TextStyle(fontSize: 14),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        formatRelativeTime(
                                          ev.createdAt,
                                          isZh: s.isZh,
                                        ),
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: YumehubColors.secondaryText(
                                            isDark,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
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

class TrendingPage extends ConsumerStatefulWidget {
  const TrendingPage({super.key, this.featured = false});

  final bool featured;

  @override
  ConsumerState<TrendingPage> createState() => _TrendingPageState();
}

class _TrendingPageState extends ConsumerState<TrendingPage> {
  String _since = 'daily';
  String? _language;
  List<RepoItem> _repos = const [];
  bool _loading = true;
  String? _error;

  static const _languages = [
    null,
    'Dart',
    'Kotlin',
    'Swift',
    'TypeScript',
    'Python',
    'Rust',
    'Go',
  ];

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
      final list = widget.featured
          ? await client.searchRepositories('stars:>50000', sort: 'stars')
          : await client.getTrendingRepos(since: _since, language: _language);
      if (mounted) {
        setState(() {
          _repos = list;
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
      appBar: AppBar(
        title: Text(
          widget.featured ? (s.isZh ? '精选' : 'Featured') : s.trending,
        ),
      ),
      body: Column(
        children: [
          if (!widget.featured) ...[
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  ChoiceChip(
                    label: Text(s.today),
                    selected: _since == 'daily',
                    onSelected: (_) {
                      setState(() => _since = 'daily');
                      _load();
                    },
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text(s.thisWeek),
                    selected: _since == 'weekly',
                    onSelected: (_) {
                      setState(() => _since = 'weekly');
                      _load();
                    },
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text(s.thisMonth),
                    selected: _since == 'monthly',
                    onSelected: (_) {
                      setState(() => _since = 'monthly');
                      _load();
                    },
                  ),
                  const SizedBox(width: 12),
                  for (final lang in _languages) ...[
                    FilterChip(
                      label: Text(lang ?? s.all),
                      selected: _language == lang,
                      onSelected: (_) {
                        setState(() => _language = lang);
                        _load();
                      },
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          Expanded(
            child: _loading
                ? const LoadingView()
                : _error != null
                    ? ErrorRetryView(
                        message: _error!,
                        retryLabel: s.retry,
                        onRetry: _load,
                      )
                    : _repos.isEmpty
                        ? EmptyStateView(message: s.noData)
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              children: [
                                YumehubGroupedSection(
                                  children: [
                                    for (final r in _repos) RepoListRow(repo: r),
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

class RepoListRow extends StatelessWidget {
  const RepoListRow({super.key, required this.repo});

  final RepoItem repo;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondary = YumehubColors.secondaryText(isDark);

    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RepositoryPage(owner: repo.owner, repo: repo.name),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            UserAvatar(
              url: repo.ownerAvatar,
              name: repo.owner,
              size: 36,
              radius: 9,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    repo.fullName,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (repo.description != null &&
                      repo.description!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      repo.description!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: secondary),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (repo.language != null) ...[
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: languageColorFor(repo.language),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          repo.language!,
                          style: TextStyle(fontSize: 12, color: secondary),
                        ),
                        const SizedBox(width: 12),
                      ],
                      const Icon(
                        CupertinoIcons.star_fill,
                        size: 12,
                        color: Color(0xFFFF9500),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        formatCompactCount(repo.stars),
                        style: TextStyle(fontSize: 12, color: secondary),
                      ),
                      const SizedBox(width: 12),
                      Icon(
                        CupertinoIcons.arrow_branch,
                        size: 12,
                        color: secondary,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        formatCompactCount(repo.forks),
                        style: TextStyle(fontSize: 12, color: secondary),
                      ),
                    ],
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
