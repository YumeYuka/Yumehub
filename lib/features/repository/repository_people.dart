import 'package:yumehub/core/network/access_error.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/profile/profile_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/empty_scene.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class RepositoryPeople extends ConsumerStatefulWidget {
  const RepositoryPeople(this.repo, {super.key, required this.watchers});
  final RepoItem repo;
  final bool watchers;
  @override
  ConsumerState<RepositoryPeople> createState() => _PeopleState();
}

class _PeopleState extends ConsumerState<RepositoryPeople> {
  final people = <String, UserProfile>{};
  bool refreshing = false,
      more = true,
      loading = false,
      failed = false,
      search = false;
  String filter = '';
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
      refreshing = refresh;
      failed = false;
    });
    final next = refresh ? 1 : page;
    try {
      final users = await ref
          .read(githubClientProvider)
          .repositoryPeople(
            widget.repo.owner,
            widget.repo.name,
            watchers: widget.watchers,
            page: next,
          );
      if (!mounted) return;
      setState(() {
        if (refresh) people.clear();
        for (final user in users) {
          people[user.login] = user;
        }
        more = users.length == 30;
        page = next + 1;
        loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          loading = false;
          if (accessLost(error)) {
            people.clear();
            page = 1;
          }
          failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final rows = people.values
        .where((u) => u.login.toLowerCase().contains(filter))
        .toList();
    return MoeRootPage(
      title: widget.watchers ? (s.isZh ? '关注者' : 'Watchers') : s.contributors,
      subpage: true,
      onRefresh: () => load(refresh: true),
      onSearch: () => setState(() {
        search = !search;
        filter = '';
      }),
      slivers: [
        if (search)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: CupertinoSearchTextField(
                autofocus: true,
                placeholder: s.search,
                onChanged: (v) =>
                    setState(() => filter = v.trim().toLowerCase()),
              ),
            ),
          ),
        SkeletonSliver.cards(
          ids: [for (final user in rows) user.login],
          loading: loading && (people.isEmpty || !refreshing),
          appending: people.isNotEmpty && !refreshing,
          shape: CardShape.person,
          itemBuilder: (context, i) {
            final u = rows[i];
            return YumehubListRow(
              leading: UserAvatar(url: u.avatarUrl, name: u.login, size: 32),
              title: u.login,
              subtitle: u.name == u.login ? null : u.name,
              onTap: () => Navigator.push(
                context,
                MoePageRoute(builder: (_) => ProfilePage(login: u.login)),
              ),
            );
          },
        ),
        SliverToBoxAdapter(
          child: loading
              ? null
              : failed
              ? ErrorRetryView(
                  message: s.loadFailed,
                  retryLabel: s.retry,
                  onRetry: () => load(refresh: refreshing),
                )
              : more
              ? TextButton(
                  onPressed: load,
                  child: Text(s.isZh ? '加载更多' : 'Load more'),
                )
              : rows.isEmpty
              ? SceneMessage(EmptyScene.search, s.noData)
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}
