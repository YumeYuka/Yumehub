import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/locale/app_strings.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/repositories/repositories_page.dart';
import 'package:yumehub/features/repository/repository_page.dart';
import 'package:yumehub/features/worklist/my_work_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/moe_segmented.dart';
import 'collections_page.dart';

typedef _Shortcut = ({String title, IconData icon, Color color, Widget page});
Map<String, _Shortcut> _shortcuts(AppStrings s) => {
  'issues': (
    title: s.issues,
    icon: LucideIcons.circleDot,
    color: YumehubColors.homeIssues,
    page: const MyWorkPage(isPullRequest: false),
  ),
  'pulls': (
    title: s.pullRequests,
    icon: LucideIcons.gitPullRequest,
    color: YumehubColors.homePullRequests,
    page: const MyWorkPage(isPullRequest: true),
  ),
  'repos': (
    title: s.isZh ? '存储库' : 'Repositories',
    icon: LucideIcons.bookMarked,
    color: YumehubColors.repositoryIcon,
    page: const RepositoriesPage(),
  ),
  'orgs': (
    title: s.isZh ? '组织' : 'Organizations',
    icon: LucideIcons.building2,
    color: YumehubColors.organizationIcon,
    page: const CollectionsPage(kind: CollectionKind.organizations),
  ),
  'stars': (
    title: s.starred,
    icon: CupertinoIcons.star_fill,
    color: YumehubColors.homeStarred,
    page: const RepositoriesPage(starredOnly: true),
  ),
  'discussions': (
    title: s.discussions,
    icon: LucideIcons.messagesSquare,
    color: YumehubColors.homeDiscussions,
    page: const CollectionsPage(kind: CollectionKind.discussions),
  ),
  'projects': (
    title: s.isZh ? '项目' : 'Projects',
    icon: LucideIcons.panelsTopLeft,
    color: YumehubColors.homeProjects,
    page: const CollectionsPage(kind: CollectionKind.projects),
  ),
};

class HomePage extends ConsumerWidget {
  const HomePage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(appPreferencesProvider);
    final s = prefs.strings;
    final items = _shortcuts(s);
    final shown = prefs.workOrder
        .takeWhile((id) => id != '|')
        .map((id) => items[id]!)
        .toList();
    void edit() =>
        showMoePanel<void>(context: context, builder: (_) => const _EditHome());
    void push(Widget page) =>
        Navigator.of(context).push(MoePageRoute(builder: (_) => page));
    return MoeRootPage(
      title: s.tabHome,
      action: MoeAction(
        LucideIcons.pencil,
        s.isZh ? '编辑首页' : 'Edit Home',
        edit,
      ),
      slivers: [
        SliverToBoxAdapter(
          child: YumehubGroupedSection(
            header: s.myWork,
            children: [
              if (shown.isEmpty)
                YumehubListRow(
                  title: s.isZh ? '从下方添加首页入口' : 'Add shortcuts below',
                  onTap: edit,
                  showChevron: false,
                ),
              for (final item in shown)
                YumehubListRow(
                  title: item.title,
                  leading: YumehubIconBadge(icon: item.icon, color: item.color),
                  onTap: () => push(item.page),
                ),
            ],
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
        SliverToBoxAdapter(
          child: YumehubGroupedSection(
            header: s.isZh ? '收藏的仓库' : 'Favorite repositories',
            children: [
              if (prefs.favorites.isEmpty)
                YumehubListRow(
                  title: s.isZh ? '还没有收藏仓库' : 'No favorite repositories yet',
                  subtitle: s.isZh
                      ? '打开仓库详情，点击右上角收藏'
                      : 'Open a repository and tap Favorite in the top right',
                  showChevron: false,
                  onTap: edit,
                ),
              for (final name in prefs.favorites)
                YumehubListRow(
                  title: name,
                  leading: UserAvatar(
                    url: 'https://github.com/${name.split('/').first}.png',
                    size: 28,
                    radius: 7,
                  ),
                  onLongPress: edit,
                  onTap: () => push(
                    RepositoryPage(
                      owner: name.split('/').first,
                      repo: name.split('/').last,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EditHome extends ConsumerStatefulWidget {
  const _EditHome();
  @override
  ConsumerState<_EditHome> createState() => _EditHomeState();
}

class _EditHomeState extends ConsumerState<_EditHome> {
  late final original = ref.read(appPreferencesProvider);
  late final shown = original.workOrder.takeWhile((id) => id != '|').toList();
  late final hidden = original.workOrder
      .skip(original.workOrder.indexOf("|") + 1)
      .toList();
  late final favorites = original.favorites.toList();
  int tab = 0;
  int searchId = 0;
  bool loading = false, failed = false;
  Timer? debounce;
  List<RepoItem> results = [];
  String query = '';
  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  void search(String input) {
    final term = input.trim();
    query = input;
    final id = ++searchId;
    debounce?.cancel();
    setState(() {
      results = [];
      loading = term.isNotEmpty;
      failed = false;
    });
    if (term.isEmpty) return;
    debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final found = await ref
            .read(githubClientProvider)
            .searchRepositories(term);
        if (mounted && id == searchId) {
          setState(() {
            results = found;
            loading = false;
          });
        }
      } catch (_) {
        if (mounted && id == searchId) {
          setState(() {
            failed = true;
            loading = false;
          });
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = original.strings;
    final zh = s.isZh;
    final shortcuts = _shortcuts(s);
    Widget group(List<String> data, String label, {List<String>? destination}) {
      final remove = data != hidden;
      return YumehubGroupedSection(
        header: label,
        children: [
          if (data.isEmpty)
            YumehubListRow(
              title: data == favorites
                  ? (zh ? '还没有收藏仓库' : 'No pinned repositories')
                  : data == shown
                  ? (zh ? '从下方添加首页入口' : 'Add shortcuts below')
                  : (zh ? '所有入口均已显示' : 'All shortcuts are shown'),
            ),
          if (data.isNotEmpty)
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: data.length,
              onReorderItem: (from, to) =>
                  setState(() => data.insert(to, data.removeAt(from))),
              itemBuilder: (context, i) {
                final key = data[i];
                final entry = shortcuts[key];
                return YumehubListRow(
                  key: ValueKey(key),
                  leading: entry != null
                      ? YumehubIconBadge(icon: entry.icon, color: entry.color)
                      : Icon(
                          remove
                              ? LucideIcons.circleMinus
                              : LucideIcons.circlePlus,
                          color: remove
                              ? YumehubColors.closedRed(
                                  Theme.of(context).brightness ==
                                      Brightness.dark,
                                )
                              : YumehubColors.openGreen(
                                  Theme.of(context).brightness ==
                                      Brightness.dark,
                                ),
                        ),
                  title: entry?.title ?? key,
                  showChevron: false,
                  onTap: () => setState(() {
                    destination?.add(key);
                    data.removeAt(i);
                  }),
                  trailing: ReorderableDragStartListener(
                    index: i,
                    child: Icon(
                      LucideIcons.menu,
                      color: YumehubColors.secondaryText(
                        Theme.of(context).brightness == Brightness.dark,
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: MediaQuery.viewInsetsOf(context).bottom > 0 ? 1 : .56,
        child: Column(
          children: [
            MoeSheetHeader(
              zh ? '编辑首页' : 'Edit Home',
              onSave: () async {
                final notifier = ref.read(appPreferencesProvider.notifier);
                final order = [...shown, '|', ...hidden];
                await Future.wait([
                  notifier.setWorkOrder(order),
                  notifier.setFavorites(favorites),
                ]);
                if (context.mounted) Navigator.pop(context);
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: MoeSegmented<int>(
                selected: tab,
                items: {0: zh ? '工作' : 'Work', 1: zh ? '收藏' : 'Favorites'},
                onSelected: (v) => setState(() => tab = v),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(top: 18, bottom: 56),
                children: tab == 0
                    ? [
                        group(
                          shown,
                          zh ? '首页显示' : 'Shown on Home',
                          destination: hidden,
                        ),
                        const SizedBox(height: 24),
                        group(
                          hidden,
                          zh ? '未显示' : 'Hidden from Home',
                          destination: shown,
                        ),
                      ]
                    : [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: CupertinoSearchTextField(
                            placeholder: s.search,
                            onChanged: search,
                          ),
                        ),
                        const SizedBox(height: 16),
                        group(favorites, zh ? '已固定' : 'Pinned'),
                        const SizedBox(height: 20),
                        if (loading && results.isEmpty)
                          const SkeletonRows(subtitle: false, size: 22),
                        if (failed)
                          TextButton(
                            onPressed: () => search(query),
                            child: Text(s.retry),
                          ),
                        if (results.isNotEmpty)
                          YumehubGroupedSection(
                            header: zh ? '搜索结果' : 'Search results',
                            children: [
                              for (final repo in results)
                                if (!favorites.contains(repo.fullName))
                                  YumehubListRow(
                                    title: repo.fullName,
                                    leading: Icon(
                                      LucideIcons.circlePlus,
                                      color: YumehubColors.openGreen(
                                        Theme.of(context).brightness ==
                                            Brightness.dark,
                                      ),
                                    ),
                                    onTap: () {
                                      if (favorites.length >= 25) {
                                        showCupertinoDialog<void>(
                                          context: context,
                                          builder: (c) => CupertinoAlertDialog(
                                            title: Text(
                                              zh
                                                  ? '最多可收藏 25 个项目'
                                                  : 'You can pin up to 25 repositories',
                                            ),
                                            actions: [
                                              CupertinoDialogAction(
                                                onPressed: () =>
                                                    Navigator.pop(c),
                                                child: Text(s.confirm),
                                              ),
                                            ],
                                          ),
                                        );
                                        return;
                                      }
                                      setState(
                                        () => favorites.add(repo.fullName),
                                      );
                                    },
                                    showChevron: false,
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
