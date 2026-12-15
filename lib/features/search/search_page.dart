import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/explore/explore_page.dart';
import 'package:yumehub/features/profile/profile_page.dart';
import 'package:yumehub/features/workdetail/work_detail_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.initialQuery});

  final String? initialQuery;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage>
    with SingleTickerProviderStateMixin {
  late final TextEditingController _controller;
  late final TabController _tabController;
  bool _loading = false;
  String? _error;
  List<RepoItem> _repos = const [];
  List<UserProfile> _users = const [];
  List<WorkItem> _issues = const [];

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery ?? '');
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging && _controller.text.trim().isNotEmpty) {
        _runSearch();
      }
    });
    if ((widget.initialQuery ?? '').trim().isNotEmpty) {
      _runSearch();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final q = _controller.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = ref.read(githubClientProvider);
      switch (_tabController.index) {
        case 0:
          _repos = await client.searchRepositories(q);
          break;
        case 1:
          _users = await client.searchUsers(q);
          break;
        case 2:
          _issues = await client.searchIssues(q);
          break;
      }
      if (mounted) setState(() => _loading = false);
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
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: TextField(
            controller: _controller,
            autofocus: (widget.initialQuery ?? '').isEmpty,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _runSearch(),
            decoration: InputDecoration(
              hintText: s.searchHint,
              filled: true,
              fillColor: YumehubColors.elevatedBackground(isDark),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              suffixIcon: IconButton(
                icon: const Icon(CupertinoIcons.search, size: 18),
                onPressed: _runSearch,
              ),
            ),
          ),
        ),
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: s.repositories),
            Tab(text: s.users),
            Tab(text: s.issues),
          ],
        ),
      ),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorRetryView(
                  message: _error!,
                  retryLabel: s.retry,
                  onRetry: _runSearch,
                )
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _repos.isEmpty
                        ? EmptyStateView(message: s.noData)
                        : ListView(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            children: [
                              YumehubGroupedSection(
                                children: [
                                  for (final r in _repos) RepoListRow(repo: r),
                                ],
                              ),
                            ],
                          ),
                    _users.isEmpty
                        ? EmptyStateView(message: s.noData)
                        : ListView(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            children: [
                              YumehubGroupedSection(
                                children: [
                                  for (final u in _users)
                                    YumehubListRow(
                                      leading: UserAvatar(
                                        url: u.avatarUrl,
                                        name: u.login,
                                        size: 36,
                                      ),
                                      title: u.login,
                                      onTap: () => Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              ProfilePage(login: u.login),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                    _issues.isEmpty
                        ? EmptyStateView(message: s.noData)
                        : ListView(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            children: [
                              YumehubGroupedSection(
                                children: [
                                  for (final w in _issues)
                                    YumehubListRow(
                                      leading: YumehubIconBadge(
                                        icon: w.isPullRequest
                                            ? CupertinoIcons.arrow_branch
                                            : CupertinoIcons.smallcircle_circle,
                                        color: w.state == 'open'
                                            ? YumehubColors.openGreen(isDark)
                                            : YumehubColors.mergedPurple(isDark),
                                      ),
                                      title: w.title,
                                      subtitle:
                                          '${w.repoFullName} #${w.number} · ${w.authorLogin}',
                                      onTap: () {
                                        final parts = w.repoFullName.split('/');
                                        if (parts.length == 2) {
                                          Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) => WorkDetailPage(
                                                owner: parts[0],
                                                repo: parts[1],
                                                number: w.number,
                                                isPullRequest: w.isPullRequest,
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
                  ],
                ),
    );
  }
}
