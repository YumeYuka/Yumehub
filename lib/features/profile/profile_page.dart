import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/api/profile.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/auth/login_page.dart';
import 'package:yumehub/features/home/collections_page.dart';
import 'package:yumehub/features/repositories/repositories_page.dart';
import 'package:yumehub/features/settings/settings_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/state_views.dart';
import 'contributions.dart';
import 'edit_profile.dart';
import 'status_sheet.dart';
import 'profile_detail_row.dart';
import 'package:yumehub/ui/widgets/moe_menu.dart';

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key, this.login});
  final String? login;
  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  UserProfile? user;
  ProfileDetails info = const ProfileDetails();
  bool loading = true, failed = false, changing = false;
  bool? following;
  String? readme;
  bool readmeFailed = false, reading = false;
  int generation = 0;
  late final login = widget.login ?? ref.read(authProvider).activeLogin!;
  late final self =
      login.toLowerCase() == ref.read(authProvider).activeLogin?.toLowerCase();
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final id = ++generation;
    final api = ref.read(githubClientProvider);
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final profile = self
          ? await api.getCurrentUser()
          : await api.getUser(login);
      if (!mounted || id != generation) return;
      setState(() {
        user = profile;
        loading = false;
      });
      await Future.wait([
        if (!profile.isOrganization) loadDetails(id),
        loadReadme(id, profile.isOrganization),
      ]);
    } catch (_) {
      if (mounted && id == generation) {
        setState(() {
          failed = true;
          loading = false;
          reading = false;
        });
      }
    }
  }

  Future<void> loadDetails(int id) async {
    try {
      final details = await ref
          .read(githubClientProvider)
          .profileDetails(login);
      if (!mounted || id != generation) return;
      setState(() {
        info = details;
        following = details.following;
      });
    } catch (_) {
      // Extra GraphQL fields may be unavailable on public REST profiles.
    }
  }

  Future<void> loadReadme(int id, bool organization) async {
    setState(() => reading = true);
    try {
      final doc = await ref
          .read(githubClientProvider)
          .profileReadme(login, organization: organization);
      if (!mounted || id != generation) return;
      setState(() {
        readme = doc;
        readmeFailed = false;
        reading = false;
      });
    } catch (_) {
      if (!mounted || id != generation) return;
      setState(() {
        readmeFailed = true;
        reading = false;
      });
    }
  }

  Future<T?> push<T>(Widget page) =>
      Navigator.push<T>(context, MoePageRoute(builder: (_) => page));
  Future<void> accounts(BuildContext anchor) async {
    final auth = ref.read(authProvider);
    final s = ref.read(appPreferencesProvider).strings;
    final selected = await showMoeMenu<String>(
      context: anchor,
      belowAnchor: true,
      entries: [
        for (final account in auth.accounts)
          MoeMenuEntry(
            value: account.login,
            title: account.login,
            icon: UserAvatar(
              url: account.avatarUrl,
              name: account.login,
              size: 24,
            ),
            trailing: account.login == auth.activeLogin
                ? const Icon(LucideIcons.check, size: 20)
                : null,
          ),
        if (auth.accounts.length < 3)
          MoeMenuEntry(
            value: '',
            title: s.addAccount,
            icon: const Icon(LucideIcons.userPlus),
          ),
      ],
    );
    if (!mounted || selected == null) return;
    if (selected.isEmpty) {
      push(const LoginPage(isAddingAccount: true));
    } else if (selected != auth.activeLogin) {
      ref.read(authProvider.notifier).switchAccount(selected);
    }
  }

  Future<void> edit() async {
    final result = await push<UserProfile>(EditProfilePage(user));
    if (mounted && result != null) {
      setState(() {
        user = result;
        failed = false;
      });
      await ref.read(authProvider.notifier).updateAccount(result);
    }
  }

  Future<void> follow() async {
    final next = following != true;
    setState(() => changing = true);
    try {
      await ref.read(githubClientProvider).setFollowing(login, next);
      if (mounted) setState(() => following = next);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ref.read(appPreferencesProvider).strings.loadFailed),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => changing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    final fallback = self ? ref.watch(authProvider).activeAccount : null;
    final name = user?.name ?? fallback?.name ?? login;
    final bio = user?.bio ?? fallback?.bio;
    final sub = TextStyle(
      fontSize: 13,
      height: 18 / 13,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final status = info.status;
    final org = user?.isOrganization == true;
    void collection(CollectionKind kind) =>
        push(CollectionsPage(kind: kind, login: login));
    Widget button(IconData icon, String label, VoidCallback? tap) => Expanded(
      child: MoeGlass(
        child: InkWell(
          onTap: tap,
          child: SizedBox(
            height: 58,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 22),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: const TextStyle(fontSize: 12, height: 16 / 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Widget link(
      String label,
      int? count,
      IconData icon,
      Color color,
      VoidCallback tap,
    ) => YumehubListRow(
      leading: YumehubIconBadge(icon: icon, color: color),
      title: label,
      trailingText: count?.toString(),
      onTap: tap,
    );
    Widget field(
      String label,
      String value,
      IconData icon, {
      VoidCallback? tap,
    }) =>
        ProfileDetailRow(icon: icon, title: value, subtitle: label, onTap: tap);
    final readmeUri = Uri.https(
      'github.com',
      org
          ? '/$login/.github/blob/HEAD/profile/README.md'
          : '/$login/$login/blob/HEAD/README.md',
    );
    void web(String url) {
      final uri = Uri.tryParse(url);
      if (uri != null && ['https', 'http', 'mailto'].contains(uri.scheme)) {
        launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    }

    const space = SizedBox(height: 12);
    return Scaffold(
      appBar: MoeBar(
        actions: [
          Builder(
            builder: (anchor) => MoeAction(
              self ? LucideIcons.users : LucideIcons.userPlus,
              self ? s.switchAccount : (zh ? '用户操作' : 'User actions'),
              () async {
                if (self) {
                  await accounts(anchor);
                  return;
                }
                final action = await showMoeMenu<String>(
                  context: anchor,
                  belowAnchor: true,
                  entries: [
                    if (!org)
                      MoeMenuEntry(
                        value: 'follow',
                        title: zh ? '关注用户' : 'Follow user',
                        icon: const Icon(LucideIcons.userPlus),
                        enabled: following != null && !changing,
                        trailing: following == true
                            ? const Icon(LucideIcons.check, size: 20)
                            : null,
                      ),
                    MoeMenuEntry(
                      value: 'report',
                      title: zh ? '举报用户' : 'Report user',
                      destructive: true,
                      icon: const Icon(LucideIcons.flag),
                    ),
                  ],
                );
                if (!mounted) return;
                if (action == 'follow') await follow();
                if (action == 'report') {
                  web(
                    Uri.https('github.com', '/contact/report-abuse', {
                      'report': login,
                    }).toString(),
                  );
                }
              },
            ),
          ),
        ],
      ),
      body: MoeRefresh(
        onRefresh: load,
        child: ListView(
          physics: const MoeRefreshPhysics(),
          padding: const EdgeInsets.only(top: 15, bottom: 60),
          children: [
            SkeletonSwap(
              placeholder: const HeaderSkeleton(profile: true),
              child: loading && user == null && fallback == null
                  ? null
                  : Column(
                      children: [
                        Center(
                          child: UserAvatar(
                            url: user?.avatarUrl ?? fallback?.avatarUrl,
                            name: login,
                            size: 100,
                            radius: org ? 20 : 50,
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 28,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  name.isEmpty ? login : name,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w500,
                                    fontSize: 20,
                                    height: 26 / 20,
                                  ),
                                ),
                              ),
                              if (self)
                                Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: InkWell(
                                    onTap: () async {
                                      final saved = await showMoeSheet<bool>(
                                        context,
                                        StatusSheet(status),
                                        height: 1,
                                      );
                                      if (saved == true && mounted) load();
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.all(3),
                                      child: status?['emoji'] == null
                                          ? const Icon(
                                              LucideIcons.smile,
                                              size: 20,
                                            )
                                          : StatusEmoji(status!['emoji']),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (!org)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: SkeletonSwap(
                              placeholder: const AudienceSkeleton(),
                              child: loading && user == null
                                  ? null
                                  : Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        InkWell(
                                          onTap: () => collection(
                                            CollectionKind.followers,
                                          ),
                                          child: Text(
                                            '${user?.followers ?? '–'} ${zh ? '个关注者' : 'followers'}',
                                            style: sub,
                                          ),
                                        ),
                                        Text(' · ', style: sub),
                                        InkWell(
                                          onTap: () => collection(
                                            CollectionKind.following,
                                          ),
                                          child: Text(
                                            '${user?.following ?? '–'} ${zh ? '关注' : 'following'}',
                                            style: sub,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                      ],
                    ),
            ),
            if (self)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 32, 12, 12),
                child: Row(
                  spacing: 10,
                  children: [
                    if (self) ...[
                      button(
                        LucideIcons.camera,
                        zh ? '设置头像' : 'Set avatar',
                        () => web('https://github.com/settings/profile'),
                      ),
                      button(
                        LucideIcons.pencil,
                        zh ? '编辑信息' : 'Edit profile',
                        edit,
                      ),
                      button(
                        LucideIcons.settings,
                        s.settings,
                        () => push(const SettingsPage()),
                      ),
                    ],
                  ],
                ),
              ),
            if (!self) const SizedBox(height: 32),
            SkeletonSwap(
              placeholder: const ProfileDetailsSkeleton(),
              child: loading && user == null
                  ? null
                  : YumehubGroupedSection(
                      dividerIndent: 62,
                      children: [
                        if (bio?.trim().isNotEmpty == true)
                          ProfileDetailRow(
                            title: bio!.trim(),
                            subtitle: zh ? '个人简介' : 'Bio',
                            icon: LucideIcons.user,
                            multiline: true,
                          ),
                        field(
                          zh ? '用户名' : 'Username',
                          login,
                          LucideIcons.atSign,
                        ),
                        if (user?.company?.isNotEmpty == true)
                          field(
                            zh ? '公司' : 'Company',
                            user!.company!,
                            LucideIcons.building,
                          ),
                        if (user?.location?.isNotEmpty == true)
                          field(
                            zh ? '地点' : 'Location',
                            user!.location!,
                            LucideIcons.mapPin,
                          ),
                        if (user?.hireable == true)
                          ProfileDetailRow(
                            title: zh ? '接受工作机会' : 'Available for hire',
                            icon: LucideIcons.briefcase,
                          ),
                        if (user?.email?.isNotEmpty == true)
                          field(
                            zh ? '公开邮箱' : 'Email',
                            user!.email!,
                            LucideIcons.mail,
                            tap: () => web('mailto:${user!.email}'),
                          ),
                        if (user?.blog?.isNotEmpty == true)
                          field(
                            zh ? '个人网站' : 'Website',
                            user!.blog!,
                            LucideIcons.globe,
                            tap: () => web(
                              user!.blog!.contains('://')
                                  ? user!.blog!
                                  : 'https://${user!.blog}',
                            ),
                          ),
                        if (RegExp(
                          r'^[A-Za-z0-9_]{1,15}$',
                        ).hasMatch(user?.twitterUsername ?? ''))
                          field(
                            'Twitter',
                            '@${user!.twitterUsername}',
                            LucideIcons.atSign,
                            tap: () =>
                                web('https://x.com/${user!.twitterUsername}'),
                          ),
                        for (final url in info.links)
                          field(
                            zh ? '社交链接' : 'Social link',
                            url,
                            LucideIcons.link,
                            tap: () => web(url),
                          ),
                      ],
                    ),
            ),
            space,
            SkeletonSwap(
              placeholder: const EntrySkeleton(profile: true),
              child: loading && user == null
                  ? null
                  : YumehubGroupedSection(
                      children: [
                        link(
                          s.repositories,
                          info.repos ?? user?.publicRepos,
                          LucideIcons.bookMarked,
                          YumehubColors.repositoryIcon,
                          () => push(
                            RepositoriesPage(login: self ? null : login),
                          ),
                        ),
                        if (!org) ...[
                          link(
                            s.starred,
                            info.stars,
                            CupertinoIcons.star_fill,
                            YumehubColors.starredIcon,
                            () => push(
                              RepositoriesPage(
                                login: self ? null : login,
                                starredOnly: true,
                              ),
                            ),
                          ),
                          link(
                            zh ? '组织' : 'Organizations',
                            info.organizations,
                            LucideIcons.building2,
                            YumehubColors.organizationIcon,
                            () => collection(CollectionKind.organizations),
                          ),
                        ],
                      ],
                    ),
            ),
            space,
            if (failed)
              ErrorRetryView(
                message: s.loadFailed,
                retryLabel: s.retry,
                onRetry: load,
              ),
            if (user != null && !org) ...[
              Contributions(login, key: ValueKey(login), refresh: generation),
              space,
            ],
            if ((loading && user == null) ||
                reading ||
                readme?.trim().isNotEmpty == true)
              YumehubGroupedSection(
                key: const ValueKey('profile-readme'),
                children: [
                  SkeletonSwap(
                    placeholder: const MarkdownSkeleton(compact: true),
                    child: readme?.trim().isNotEmpty != true
                        ? null
                        : Padding(
                            padding: const EdgeInsets.all(16),
                            child: YumehubMarkdownView(
                              data: readme!,
                              baseUri: readmeUri,
                            ),
                          ),
                  ),
                ],
              ),
            if (readmeFailed && !reading && readme?.trim().isNotEmpty != true)
              YumehubGroupedSection(
                children: [
                  YumehubListRow(
                    title: zh
                        ? 'README 加载失败，请重试'
                        : 'Unable to load README. Please retry',
                    trailingText: s.retry,
                    showChevron: false,
                    onTap: reading || loading
                        ? null
                        : () => loadReadme(generation, org),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
