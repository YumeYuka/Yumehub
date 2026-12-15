import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/repositories/repositories_page.dart';
import 'package:yumehub/features/repository/repository_page.dart';
import 'package:yumehub/features/search/search_page.dart';
import 'package:yumehub/features/settings/settings_page.dart';
import 'package:yumehub/features/worklist/my_work_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage>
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
      final events = await ref.read(githubClientProvider).getReceivedEvents(login);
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
    final prefs = ref.watch(appPreferencesProvider);
    final s = prefs.strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: Text(
          s.tabHome,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: const Icon(CupertinoIcons.search),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SearchPage()),
            ),
          ),
          IconButton(
            icon: const Icon(CupertinoIcons.gear),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsPage()),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 110),
          children: [
            YumehubGroupedSection(
              header: s.myWork,
              children: [
                YumehubListRow(
                  leading: YumehubIconBadge(
                    icon: CupertinoIcons.smallcircle_circle,
                    color: YumehubColors.openGreen(isDark),
                  ),
                  title: s.issues,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const MyWorkPage(isPullRequest: false),
                    ),
                  ),
                ),
                YumehubListRow(
                  leading: YumehubIconBadge(
                    icon: CupertinoIcons.arrow_branch,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  title: s.pullRequests,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const MyWorkPage(isPullRequest: true),
                    ),
                  ),
                ),
                YumehubListRow(
                  leading: const YumehubIconBadge(
                    icon: CupertinoIcons.book_fill,
                    color: Color(0xFF5856D6),
                  ),
                  title: s.repositories,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const RepositoriesPage(starredOnly: false),
                    ),
                  ),
                ),
                YumehubListRow(
                  leading: const YumehubIconBadge(
                    icon: CupertinoIcons.star_fill,
                    color: Color(0xFFFF9500),
                  ),
                  title: s.starred,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const RepositoriesPage(starredOnly: true),
                    ),
                  ),
                ),
              ],
            ),
            if (prefs.favorites.isNotEmpty) ...[
              const SizedBox(height: 20),
              YumehubGroupedSection(
                header: s.favorites,
                children: [
                  for (final fullName in prefs.favorites)
                    YumehubListRow(
                      leading: const YumehubIconBadge(
                        icon: CupertinoIcons.bookmark_fill,
                        color: Color(0xFFFF375F),
                      ),
                      title: fullName,
                      onTap: () {
                        final parts = fullName.split('/');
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
                    ),
                ],
              ),
            ],
            const SizedBox(height: 20),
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
              EmptyStateView(message: s.noData)
            else
              YumehubGroupedSection(
                header: s.recentActivity,
                children: [
                  for (final ev in _events)
                    YumehubListRow(
                      leading: UserAvatar(
                        url: ev.actorAvatar,
                        name: ev.actorLogin,
                        size: 34,
                      ),
                      title: '${ev.actorLogin} ${ev.actionText} ${ev.repoName}',
                      subtitle: formatRelativeTime(ev.createdAt, isZh: s.isZh),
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
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
