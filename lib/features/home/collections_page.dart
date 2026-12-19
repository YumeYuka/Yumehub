import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/core/network/access_error.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/discussiondetail/discussions_page.dart';
import 'package:yumehub/features/profile/profile_page.dart';
import 'package:yumehub/features/repositories/repositories_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

enum CollectionKind {
  organizations,
  followers,
  following,
  discussions,
  projects,
}

class CollectionsPage extends ConsumerStatefulWidget {
  const CollectionsPage({super.key, required this.kind, this.login});
  final CollectionKind kind;
  final String? login;
  @override
  ConsumerState<CollectionsPage> createState() => _CollectionsPageState();
}

class _CollectionsPageState extends ConsumerState<CollectionsPage> {
  List<Object> rows = [];
  String query = '';
  bool refreshing = false, more = true, loading = false, failed = false;
  int page = 1;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool refresh = false}) async {
    if (loading) return;
    final requested = refresh ? 1 : page;
    setState(() {
      refreshing = refresh;
      loading = true;
      failed = false;
    });
    final client = ref.read(githubClientProvider);
    final login = widget.login ?? ref.read(authProvider).activeLogin!;
    try {
      final List<Object> list = await switch (widget.kind) {
        CollectionKind.organizations => client.getOrganizations(
          widget.login,
          page: requested,
        ),
        CollectionKind.followers => client.getFollowers(login, page: requested),
        CollectionKind.following => client.getFollowing(login, page: requested),
        CollectionKind.discussions => client.viewerDiscussions(login),
        CollectionKind.projects => client.viewerProjects(),
      };
      if (mounted) {
        setState(() {
          if (refresh) rows.clear();
          rows.addAll(list);
          more = list.length == 30 && widget.kind.index < 3;
          page = requested + 1;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          if (accessLost(error)) {
            rows.clear();
            page = 1;
          }
          failed = true;
        });
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final labels = s.isZh
        ? ['组织', '关注者', '关注', '讨论', '项目']
        : [
            'Organizations',
            'Followers',
            'Following',
            'Discussions',
            'Projects',
          ];
    void open(Widget page) =>
        Navigator.push(context, MoePageRoute(builder: (_) => page));
    final list = rows
        .where(
          (row) =>
              (row is UserProfile
                      ? row.login
                      : (row as Map)['title'].toString())
                  .toLowerCase()
                  .contains(query.toLowerCase()),
        )
        .toList();
    return Scaffold(
      appBar: MoeBar(title: labels[widget.kind.index]),
      body: MoeRefresh(
        onRefresh: () => load(refresh: true),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 42),
          physics: const MoeRefreshPhysics(),
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: CupertinoSearchTextField(
                placeholder: s.search,
                onChanged: (q) => setState(() => query = q),
              ),
            ),
            if (list.isNotEmpty || loading && rows.isEmpty)
              SkeletonSwap(
                placeholder: const SkeletonRows(),
                child: list.isEmpty
                    ? null
                    : YumehubGroupedSection(
                        children: [
                          for (final row in list)
                            if (row is UserProfile)
                              YumehubListRow(
                                leading: UserAvatar(
                                  url: row.avatarUrl,
                                  name: row.login,
                                  size: 36,
                                  radius:
                                      widget.kind ==
                                          CollectionKind.organizations
                                      ? 9
                                      : null,
                                ),
                                title: row.login,
                                subtitle: row.name,
                                onTap: () => open(
                                  widget.kind == CollectionKind.organizations
                                      ? RepositoriesPage(login: row.login)
                                      : ProfilePage(login: row.login),
                                ),
                              )
                            else if (row is Map<String, dynamic>)
                              YumehubListRow(
                                title: row['title'] ?? '',
                                subtitle:
                                    row['repository']?['nameWithOwner'] ??
                                    row['shortDescription'],
                                onTap: () {
                                  if (widget.kind == CollectionKind.projects) {
                                    final uri = Uri.tryParse(row['url'] ?? '');
                                    if (uri?.scheme == 'https' &&
                                        uri?.host == 'github.com') {
                                      launchUrl(uri!);
                                    }
                                    return;
                                  }
                                  open(
                                    DiscussionDetailPage(
                                      item: DiscussionItem(
                                        number: row['number'],
                                        title: row['title'],
                                        body: row['body'] ?? '',
                                        authorLogin:
                                            row['author']?['login'] ?? 'ghost',
                                        authorAvatar:
                                            row['author']?['avatarUrl'],
                                        categoryName:
                                            row['category']?['name'] ?? '',
                                        createdAt: DateTime.tryParse(
                                          row['createdAt'] ?? '',
                                        ),
                                        commentsCount:
                                            row['comments']?['totalCount'] ?? 0,
                                        isAnswered: row['isAnswered'] == true,
                                      ),
                                    ),
                                  );
                                },
                              ),
                        ],
                      ),
              ),
            if (loading && !refreshing && rows.isNotEmpty)
              const SkeletonRow()
            else if (failed)
              ErrorRetryView(
                message: s.loadFailed,
                retryLabel: s.retry,
                onRetry: () => load(refresh: refreshing),
              )
            else if (!loading && list.isEmpty)
              EmptyStateView(message: s.noData),
            if (!loading && !failed && more)
              TextButton(
                onPressed: load,
                child: Text(s.isZh ? '加载更多' : 'Load more'),
              ),
          ],
        ),
      ),
    );
  }
}
