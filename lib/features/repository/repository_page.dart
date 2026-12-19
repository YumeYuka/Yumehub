import 'package:yumehub/features/repositories/star_lists.dart';
import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/core/network/access_error.dart';
import 'package:yumehub/ui/widgets/moe_animated_icon.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_menu.dart';
import 'dart:math' as math;
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:yumehub/features/markdown/documents.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';
import 'package:yumehub/features/worklist/issue_composer.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'repository_people.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/locale/app_strings.dart';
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
  const RepositoryPage({super.key, required this.owner, required this.repo});

  final String owner;
  final String repo;

  @override
  ConsumerState<RepositoryPage> createState() => _RepositoryPageState();
}

class _RepositoryPageState extends ConsumerState<RepositoryPage> {
  RepoItem? item;
  String? readme;
  bool loading = true,
      failed = false,
      docLoading = true,
      docError = false,
      expanded = false,
      starring = false,
      forking = false;
  int generation = 0;
  Map<String, int> counts = {};
  String get owner => widget.owner;
  String get repo => widget.repo;
  String get fullName => '$owner/$repo';
  Uri get url => Uri.https('github.com', '/$fullName');
  Uri get readmeUri => Uri.https(
    'github.com',
    '/$fullName/blob/${item?.defaultBranch ?? 'HEAD'}/README.md',
  );
  AppStrings get strings => ref.read(appPreferencesProvider).strings;
  @override
  void initState() {
    super.initState();
    load();
  }

  bool active(int id) => mounted && id == generation;
  Future<void> load() async {
    final id = ++generation;
    final api = ref.read(githubClientProvider);
    setState(() {
      loading = true;
      failed = false;
    });
    // A slow README or unavailable counter must never block navigation.
    final doc = loadReadme(id);
    final stats = api
        .repositoryCounts(owner, repo)
        .then((value) {
          if (active(id)) setState(() => counts = value);
        })
        .catchError((Object _) {});
    try {
      final result = await api.getRepository(owner, repo);
      if (active(id)) setState(() => item = result);
    } catch (error) {
      if (active(id)) {
        setState(() {
          if (accessLost(error)) {
            item = null;
            readme = null;
            counts = {};
          }
          failed = true;
        });
      }
    } finally {
      if (active(id)) setState(() => loading = false);
    }
    await Future.wait([doc, stats]);
  }

  Future<void> loadReadme(int id) async {
    setState(() {
      docLoading = true;
      docError = false;
    });
    try {
      final text = await ref.read(githubClientProvider).getReadme(owner, repo);
      if (active(id) && !(failed && item == null)) {
        setState(() => readme = text);
      }
    } catch (error) {
      if (active(id)) {
        setState(() {
          if (accessLost(error)) readme = null;
          docError = true;
        });
      }
    } finally {
      if (active(id)) setState(() => docLoading = false);
    }
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> push(Widget page) =>
      Navigator.push(context, MoePageRoute(builder: (_) => page));
  Future<void> star() async {
    if (item == null || starring || loading) return;
    final current = item!, next = !current.viewerHasStarred;
    final id = generation;
    setState(() {
      starring = true;
      item = current.copyWith(
        viewerHasStarred: next,
        stars: (current.stars + (next ? 1 : -1)).clamp(0, 1 << 40),
      );
    });
    try {
      await ref.read(githubClientProvider).setStarred(owner, repo, next);
    } catch (_) {
      if (active(id)) {
        setState(() => item = current);
        message(
          strings.isZh ? '星标更新失败，已恢复' : 'Could not update star. Reverted.',
        );
      }
    } finally {
      if (mounted) setState(() => starring = false);
    }
  }

  Future<void> fork() async {
    if (forking) return;
    final s = strings, zh = s.isZh;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(zh ? '创建分支副本？' : 'Create a fork?'),
        content: Text(fullName),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(s.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(s.fork),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    setState(() => forking = true);
    try {
      final result = await ref
          .read(githubClientProvider)
          .forkRepository(owner, repo);
      message('Fork → ${result.fullName}');
    } catch (_) {
      message(zh ? '创建副本失败' : 'Unable to fork repository');
    } finally {
      if (mounted) setState(() => forking = false);
    }
  }

  Future<void> openUrl(Uri uri) async {
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
          mounted) {
        message(strings.loadFailed);
      }
    } catch (_) {
      if (mounted) message(strings.loadFailed);
    }
  }

  void favorite() {
    final prefs = ref.read(appPreferencesProvider);
    if (!prefs.favorites.contains(fullName) && prefs.favorites.length >= 25) {
      message(
        strings.isZh ? '最多收藏 25 个仓库' : 'You can pin up to 25 repositories',
      );
      return;
    }
    ref.read(appPreferencesProvider.notifier).toggleFavorite(fullName);
  }

  Future<void> license() async {
    final zh = strings.isZh;
    final data = ref.read(githubClientProvider).repositoryLicense(owner, repo);
    await push(
      Scaffold(
        appBar: MoeBar(title: zh ? '许可证' : 'License'),
        body: FutureBuilder(
          future: data,
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(
                child: Text(zh ? '无法加载许可证' : 'License unavailable'),
              );
            }
            if (!snap.hasData) {
              return const SkeletonPage(child: MarkdownSkeleton());
            }
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SelectableText(
                snap.data!,
                style: const TextStyle(fontSize: 14, height: 1.5),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget menu(bool create) {
    final s = strings, zh = s.isZh;
    final favoriteNow = ref
        .watch(appPreferencesProvider)
        .favorites
        .contains(fullName);
    final options = <({IconData icon, String title, VoidCallback action})>[
      if (create) ...[
        if (item?.hasIssues == true)
          (
            icon: LucideIcons.circleDot,
            title: zh ? '新建议题' : s.newIssue,
            action: () async {
              final work = await composeIssue(context, owner, repo);
              if (work != null && mounted) {
                message('#${work.number} ${work.title}');
                load();
              }
            },
          ),
        (
          icon: LucideIcons.gitPullRequest,
          title: zh ? '新建拉取请求' : 'New pull request',
          action: () async {
            final work = await composePull(
              context,
              owner,
              repo,
              item?.defaultBranch ?? '',
            );
            if (work != null && mounted) {
              message('#${work.number} ${work.title}');
              load();
            }
          },
        ),
        if (item?.hasDiscussions == true)
          (
            icon: LucideIcons.messagesSquare,
            title: zh ? '新建讨论' : 'New discussion',
            action: () =>
                openUrl(url.replace(path: '/$fullName/discussions/new')),
          ),
      ] else ...[
        (
          icon: favoriteNow ? LucideIcons.pinOff : LucideIcons.pin,
          title: favoriteNow
              ? (zh ? '移除收藏' : 'Unpin from home')
              : (zh ? '收藏到首页' : 'Pin to home'),
          action: favorite,
        ),
        if (item?.viewerHasStarred == true && !starring)
          (
            icon: LucideIcons.listCheck,
            title: zh ? '管理星标列表' : 'Manage lists',
            action: () => showMoePanel<void>(
              context: context,
              builder: (_) => RepositoryListsSheet(owner: owner, name: repo),
            ),
          ),
        (
          icon: LucideIcons.gitCommitHorizontal,
          title: s.commits,
          action: () => push(
            CommitsPage(owner: owner, repo: repo, branch: item?.defaultBranch),
          ),
        ),
        (
          icon: LucideIcons.activity,
          title: s.activity,
          action: () => push(RepoActivityPage(owner: owner, repo: repo)),
        ),
        (
          icon: LucideIcons.copy,
          title: zh ? '复制链接' : 'Copy link',
          action: () {
            Clipboard.setData(ClipboardData(text: url.toString()));
            message(s.copied);
          },
        ),
        (
          icon: LucideIcons.share2,
          title: zh ? '分享链接' : 'Share link',
          action: () {
            final box = context.findRenderObject() as RenderBox;
            SharePlus.instance.share(
              ShareParams(
                text: url.toString(),
                sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
              ),
            );
          },
        ),
        (
          icon: LucideIcons.externalLink,
          title: s.openInBrowser,
          action: () => openUrl(url),
        ),
      ],
    ];
    return MoeMenuButton<VoidCallback>(
      icon: create ? LucideIcons.plus : LucideIcons.ellipsis,
      tooltip: create
          ? (zh ? '新建' : 'Create')
          : (zh ? '仓库菜单' : 'Repository menu'),
      belowAnchor: true,
      entries: [
        for (final option in options)
          MoeMenuEntry(
            value: option.action,
            title: option.title,
            icon: Icon(option.icon),
          ),
      ],
      onSelected: (action) => action(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final value = item;
    return Scaffold(
      appBar: MoeBar(
        actions: [
          if (value != null && !value.archived) ...[
            menu(true),
            const SizedBox(width: 8),
          ],
          menu(false),
        ],
      ),
      body: value == null && !loading
          ? ErrorRetryView(
              message: s.loadFailed,
              retryLabel: s.retry,
              onRetry: load,
            )
          : MoeRefresh(
              onRefresh: load,
              child: ListView(
                physics: const MoeRefreshPhysics(),
                padding: const EdgeInsets.only(bottom: 60),
                children: [
                  SkeletonSwap(
                    placeholder: const HeaderSkeleton(),
                    child: value == null ? null : header(value, s),
                  ),
                  if (failed) TextButton(onPressed: load, child: Text(s.retry)),
                  SkeletonSwap(
                    placeholder: const EntrySkeleton(),
                    child: value == null ? null : navigation(value, s),
                  ),
                  const SizedBox(height: 12),
                  if (docError)
                    ErrorRetryView(
                      message: s.isZh ? 'README 加载失败' : 'Could not load README',
                      retryLabel: s.retry,
                      onRetry: () => loadReadme(generation),
                    ),
                  if (docLoading || readme?.isNotEmpty == true)
                    YumehubGroupedSection(
                      key: const ValueKey('repo-readme'),
                      children: [
                        YumehubListRow(
                          leading: const Icon(LucideIcons.bookOpen, size: 22),
                          title: 'README.md',
                          titleColor: Theme.of(
                            context,
                          ).colorScheme.onSurfaceVariant,
                          onTap: readme?.isNotEmpty != true
                              ? null
                              : () => push(
                                  DocumentReader(
                                    title: '$fullName/README.md',
                                    text: readme!,
                                    baseUri: readmeUri,
                                  ),
                                ),
                        ),
                        SkeletonSwap(
                          placeholder: const MarkdownSkeleton(
                            compact: true,
                            padding: EdgeInsets.fromLTRB(16, 6, 16, 16),
                          ),
                          child: readme?.isNotEmpty != true
                              ? null
                              : Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    6,
                                    16,
                                    16,
                                  ),
                                  child: YumehubMarkdownView(
                                    data: readme!,
                                    baseUri: readmeUri,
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

  Widget header(RepoItem r, AppStrings s) {
    final zh = s.isZh;
    final home = Uri.tryParse(r.homepage ?? '');
    final target =
        home != null &&
            home.host.isNotEmpty &&
            home.userInfo.isEmpty &&
            ['http', 'https'].contains(home.scheme)
        ? home
        : url;
    final muted = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: .62);
    final link = target == url ? 'github.com/$fullName' : target.host;
    final stars =
        '${r.stars} ${r.viewerHasStarred ? (zh ? "已星标" : "Starred") : s.star}';
    final forks = '${r.forks} ${zh ? "复刻" : "Fork"}';
    final style = Theme.of(context).textTheme.bodyMedium!.copyWith(
      fontSize: 13,
      height: 18 / 13,
      fontWeight: FontWeight.w700,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    double width(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        locale: Localizations.maybeLocaleOf(context),
        maxLines: 1,
      )..layout();
      final measured = painter.width.ceilToDouble();
      painter.dispose();
      return measured + 44; // 12dp insets, 14dp icon, 4dp gap, rounding slack
    }

    Widget pill(
      IconData icon,
      String title,
      VoidCallback? tap, {
      Color? color,
      String? label,
    }) => MoeGlass(
      child: InkWell(
        onTap: tap,
        borderRadius: BorderRadius.circular(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 34),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 4,
              children: [
                MoeAnimatedIcon(icon, size: 14, color: color),
                Flexible(
                  child: Text(
                    title,
                    semanticsLabel: label,
                    style: style,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(26, 20, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GestureDetector(
                          onTap: () => push(ProfilePage(login: r.owner)),
                          child: Text(
                            '@${r.owner}',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                              color: muted,
                            ),
                          ),
                        ),
                        Text(
                          r.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 34,
                            height: 1.28,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  GestureDetector(
                    onTap: () => push(ProfilePage(login: r.owner)),
                    child: UserAvatar(
                      url: r.ownerAvatar,
                      name: r.owner,
                      size: 55,
                      radius: 12,
                    ),
                  ),
                ],
              ),
              if (r.description?.isNotEmpty == true)
                Padding(
                  padding: const EdgeInsets.only(top: 11),
                  child: Text(
                    r.description!,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      height: 1.47,
                      color: muted,
                    ),
                  ),
                ),
              if (r.archived) Text(zh ? '已归档' : 'Archived'),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 20, 14, 14),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final available = constraints.maxWidth - 16;
              final withLabels =
                  width(link) + width(stars) + width(forks) <= available;
              final starText = withLabels ? stars : r.stars.toString();
              final forkText = withLabels ? forks : r.forks.toString();
              // Leave room for the link even for very large counts and text scales.
              final maxCountWidth = math.max(0.0, (available - 60) / 2);
              return Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: pill(LucideIcons.link, link, () => openUrl(target)),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxCountWidth),
                    child: pill(
                      r.viewerHasStarred ? Icons.star : LucideIcons.star,
                      starText,
                      starring || loading ? null : star,
                      color: YumehubColors.star,
                      label: stars,
                    ),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxCountWidth),
                    child: pill(
                      LucideIcons.bookCopy,
                      forkText,
                      forking || loading ? null : fork,
                      label: forks,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget navigation(RepoItem r, AppStrings s) {
    final zh = s.isZh;
    final pulls = counts['pullRequests'];
    final issues =
        counts['issues'] ??
        (pulls == null ? null : (r.openIssues - pulls).clamp(0, r.openIssues));
    Widget row(
      IconData icon,
      Color color,
      String name,
      VoidCallback tap, [
      Object? value,
    ]) => YumehubListRow(
      leading: YumehubIconBadge(icon: icon, color: color),
      title: name,
      onTap: tap,
      trailing: value == null
          ? null
          : ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .36,
              ),
              child: Text(
                value.toString(),
                style: TextStyle(
                  fontSize: 17,
                  height: 22 / 17,
                  letterSpacing: -.43,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
    );
    return AnimatedSize(
      alignment: Alignment.topCenter,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 500),
      curve: const _CardSizeCurve(),
      child: YumehubGroupedSection(
        children: [
          row(
            LucideIcons.codeXml,
            YumehubColors.repositoryIcon,
            s.code,
            () => push(
              WorkspacesPage(
                owner: owner,
                repo: repo,
                defaultBranch: r.defaultBranch,
              ),
            ),
            r.defaultBranch,
          ),
          if (r.hasIssues)
            row(
              LucideIcons.circleDot,
              YumehubColors.homeIssues,
              s.issues,
              () => push(
                WorkListPage(owner: owner, repo: repo, isPullRequest: false),
              ),
              issues,
            ),
          row(
            LucideIcons.gitPullRequest,
            YumehubColors.homePullRequests,
            s.pullRequests,
            () => push(
              WorkListPage(owner: owner, repo: repo, isPullRequest: true),
            ),
            pulls,
          ),
          if (counts['releases'] != 0)
            row(
              LucideIcons.tag,
              YumehubColors.repositoryIcon,
              zh ? '发行版' : s.releases,
              () => push(ReleasesPage(owner: owner, repo: repo)),
              counts['releases'],
            ),
          if (!expanded)
            row(
              LucideIcons.ellipsis,
              YumehubColors.homeProjects,
              zh ? '更多' : 'More',
              () => setState(() => expanded = true),
            )
          else ...[
            if (r.hasProjects)
              row(
                LucideIcons.columns3,
                YumehubColors.homeProjects,
                zh ? '项目' : 'Projects',
                () => openUrl(url.replace(path: '/$fullName/projects')),
              ),
            row(
              LucideIcons.circlePlay,
              YumehubColors.homeStarred,
              zh ? '操作' : s.actions,
              () => push(ActionsPage(owner: owner, repo: repo)),
            ),
            if (r.hasDiscussions)
              row(
                LucideIcons.messagesSquare,
                YumehubColors.homeDiscussions,
                s.discussions,
                () => push(DiscussionsPage(owner: owner, repo: repo)),
                counts['discussions'],
              ),
            row(
              LucideIcons.usersRound,
              YumehubColors.homeContributors,
              s.contributors,
              () => push(RepositoryPeople(r, watchers: false)),
            ),
            if ((counts['watchers'] ?? r.watchers) > 0)
              row(
                LucideIcons.eye,
                YumehubColors.homeWatchers,
                zh ? '关注者' : 'Watchers',
                () => push(RepositoryPeople(r, watchers: true)),
                counts['watchers'] ?? r.watchers,
              ),
            if (r.licenseName != null)
              row(
                LucideIcons.scale,
                YumehubColors.homeLicense,
                zh ? '许可证' : s.license,
                license,
                r.licenseName,
              ),
          ],
        ],
      ),
    );
  }
}

/// Critically damped unit step, matching Moe's CardSizeSpec stiffness of 320.
class _CardSizeCurve extends Curve {
  const _CardSizeCurve();
  @override
  double transformInternal(double t) {
    final x = math.sqrt(320) * .5 * t;
    return 1 - (1 + x) * math.exp(-x);
  }
}
