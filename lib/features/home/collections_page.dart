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
  bool more = true, loading = false, failed = false;
  int page = 1;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool refresh = false}) async {
    if (loading) return;
    setState(() {
      loading = true;
      failed = false;
      if (refresh) {
        page = 1;
        rows = [];
      }
    });
    final client = ref.read(githubClientProvider);
    final login = widget.login ?? ref.read(authProvider).activeLogin!;
    try {
      final List<Object> list = await switch (widget.kind) {
        CollectionKind.organizations => client.getOrganizations(
          widget.login,
          page: page,
        ),
        CollectionKind.followers => client.getFollowers(login, page: page),
        CollectionKind.following => client.getFollowing(login, page: page),
        CollectionKind.discussions => client.viewerDiscussions(login),
        CollectionKind.projects => client.viewerProjects(),
      };
      if (mounted) {
        setState(() {
          rows.addAll(list);
          more = list.length == 30 && widget.kind.index < 3;
          page++;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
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
      body: RefreshIndicator(
        onRefresh: () => load(refresh: true),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 42),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: CupertinoSearchTextField(
                placeholder: s.search,
                onChanged: (q) => setState(() => query = q),
              ),
            ),
            if (list.isNotEmpty)
              YumehubGroupedSection(
                children: [
                  for (final row in list)
                    if (row is UserProfile)
                      YumehubListRow(
                        leading: UserAvatar(
                          url: row.avatarUrl,
                          name: row.login,
                          size: 36,
                          radius: widget.kind == CollectionKind.organizations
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
                                authorLogin: row['author']?['login'] ?? 'ghost',
                                authorAvatar: row['author']?['avatarUrl'],
                                categoryName: row['category']?['name'] ?? '',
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
            if (loading)
              const Padding(padding: EdgeInsets.all(40), child: LoadingView())
            else if (failed)
              ErrorRetryView(
                message: s.loadFailed,
                retryLabel: s.retry,
                onRetry: load,
              )
            else if (list.isEmpty)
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
