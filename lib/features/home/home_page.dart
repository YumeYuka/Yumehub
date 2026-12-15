import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/features/repositories/repositories_page.dart';
import 'package:yumehub/features/repository/repository_page.dart';
import 'package:yumehub/features/search/search_page.dart';
import 'package:yumehub/features/worklist/my_work_page.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  void _showEditSheet() {
    final s = ref.read(appPreferencesProvider).strings;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.isZh ? '编辑首页' : 'Edit Home',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            Text(
              s.isZh
                  ? '打开任意仓库详情页，点击右上角书签即可固定到「收藏的仓库」。'
                  : 'Open any repository and tap the bookmark icon to pin it to Favorites.',
              style: TextStyle(
                fontSize: 14,
                color: YumehubColors.secondaryText(
                  Theme.of(ctx).brightness == Brightness.dark,
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonal(
                onPressed: () => Navigator.pop(ctx),
                child: Text(s.close),
              ),
            ),
          ],
        ),
      ),
    );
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
            icon: const Icon(CupertinoIcons.pencil),
            onPressed: _showEditSheet,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 10, bottom: 110),
        children: [
          YumehubGroupedSection(
            header: s.myWork,
            children: [
              YumehubListRow(
                leading: const YumehubIconBadge(
                  icon: CupertinoIcons.smallcircle_circle,
                  color: Color(0xFF2DA44E),
                ),
                title: s.issues,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const MyWorkPage(isPullRequest: false),
                  ),
                ),
              ),
              YumehubListRow(
                leading: const YumehubIconBadge(
                  icon: CupertinoIcons.arrow_branch,
                  color: Color(0xFF218BFF),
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
                  color: Color(0xFF393F46),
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
                  color: Color(0xFFEAC54F),
                ),
                title: s.starred,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const RepositoriesPage(starredOnly: true),
                  ),
                ),
              ),
              YumehubListRow(
                leading: const YumehubIconBadge(
                  icon: CupertinoIcons.chat_bubble_2_fill,
                  color: Color(0xFFA475F9),
                ),
                title: s.discussions,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const SearchPage(initialQuery: 'is:open'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          if (prefs.favorites.isEmpty)
            YumehubGroupedSection(
              header: s.isZh ? '收藏的仓库' : 'Favorites',
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 20,
                    ),
                    child: Column(
                    children: [
                      Icon(
                        CupertinoIcons.bookmark,
                        size: 28,
                        color: YumehubColors.tertiaryText(isDark),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        s.isZh ? '还没有收藏仓库' : 'No favorite repositories',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        s.isZh
                            ? '打开仓库详情，点击右上角收藏'
                            : 'Open a repository and tap bookmark to pin it',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: YumehubColors.secondaryText(isDark),
                        ),
                      ),
                    ],
                  ),
                  ),
                ),
              ],
            )
          else
            YumehubGroupedSection(
              header: s.isZh ? '收藏的仓库' : 'Favorites',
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
      ),
    );
  }
}
