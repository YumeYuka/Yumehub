import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/repositories/repositories_page.dart';
import 'package:yumehub/features/settings/settings_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key, this.login});

  final String? login;

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  UserProfile? _user;
  ContributionCalendar? _calendar;
  bool _loading = true;
  String? _error;

  bool get _isSelf {
    final active = ref.read(authProvider).activeLogin;
    return widget.login == null || widget.login == active;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final targetLogin = widget.login ?? ref.read(authProvider).activeLogin;
    if (targetLogin == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = ref.read(githubClientProvider);
      final res = await Future.wait([
        _isSelf ? client.getCurrentUser() : client.getUser(targetLogin),
        client.getContributionCalendar(targetLogin),
      ]);
      if (mounted) {
        setState(() {
          _user = res[0] as UserProfile;
          _calendar = res[1] as ContributionCalendar?;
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

  void _showEditSheet(UserProfile user) {
    final s = ref.read(appPreferencesProvider).strings;
    final nameCtrl = TextEditingController(text: user.name ?? '');
    final bioCtrl = TextEditingController(text: user.bio ?? '');
    final companyCtrl = TextEditingController(text: user.company ?? '');
    final locationCtrl = TextEditingController(text: user.location ?? '');
    final blogCtrl = TextEditingController(text: user.blog ?? '');

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.editProfile,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(labelText: s.isZh ? '昵称' : 'Name'),
              ),
              TextField(
                controller: bioCtrl,
                decoration: InputDecoration(labelText: s.bio),
              ),
              TextField(
                controller: companyCtrl,
                decoration: InputDecoration(labelText: s.company),
              ),
              TextField(
                controller: locationCtrl,
                decoration: InputDecoration(labelText: s.location),
              ),
              TextField(
                controller: blogCtrl,
                decoration: InputDecoration(labelText: s.website),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await ref.read(githubClientProvider).updateProfile(
                          name: nameCtrl.text,
                          bio: bioCtrl.text,
                          company: companyCtrl.text,
                          location: locationCtrl.text,
                          blog: blogCtrl.text,
                        );
                    _load();
                  },
                  child: Text(s.save),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final u = _user;

    return Scaffold(
      appBar: AppBar(
        title: Text(u?.login ?? s.profile),
        actions: [
          if (_isSelf && u != null)
            IconButton(
              icon: const Icon(CupertinoIcons.pencil),
              onPressed: () => _showEditSheet(u),
            ),
          if (_isSelf)
            IconButton(
              icon: const Icon(CupertinoIcons.gear),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsPage()),
              ),
            ),
        ],
      ),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorRetryView(
                  message: _error!,
                  retryLabel: s.retry,
                  onRetry: _load,
                )
              : u == null
                  ? EmptyStateView(message: s.noData)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.only(top: 8, bottom: 40),
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Container(
                              padding: const EdgeInsets.all(18),
                              decoration: BoxDecoration(
                                color: YumehubColors.elevatedBackground(isDark),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      UserAvatar(
                                        url: u.avatarUrl,
                                        name: u.login,
                                        size: 64,
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              (u.name ?? '').isNotEmpty
                                                  ? u.name!
                                                  : u.login,
                                              style: const TextStyle(
                                                fontSize: 20,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            Text(
                                              '@${u.login}',
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                color:
                                                    YumehubColors.secondaryText(
                                                  isDark,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (u.bio != null && u.bio!.isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    Text(
                                      u.bio!,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 14),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceAround,
                                    children: [
                                      _MetricTile(
                                        value: formatCompactCount(u.publicRepos),
                                        label: s.repositories,
                                        onTap: () => Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) => RepositoriesPage(
                                              login: u.login,
                                              starredOnly: false,
                                            ),
                                          ),
                                        ),
                                      ),
                                      _MetricTile(
                                        value: formatCompactCount(u.followers),
                                        label: s.followers,
                                        onTap: () => Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) => UserListPage(
                                              login: u.login,
                                              following: false,
                                            ),
                                          ),
                                        ),
                                      ),
                                      _MetricTile(
                                        value: formatCompactCount(u.following),
                                        label: s.following,
                                        onTap: () => Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) => UserListPage(
                                              login: u.login,
                                              following: true,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_calendar != null) ...[
                            const SizedBox(height: 16),
                            _buildContributionCard(_calendar!, s, isDark),
                          ],
                          const SizedBox(height: 16),
                          YumehubGroupedSection(
                            children: [
                              YumehubListRow(
                                leading: const YumehubIconBadge(
                                  icon: CupertinoIcons.book_fill,
                                  color: Color(0xFF5856D6),
                                ),
                                title: s.repositories,
                                trailingText: '${u.publicRepos}',
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => RepositoriesPage(
                                      login: u.login,
                                      starredOnly: false,
                                    ),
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
                                    builder: (_) => RepositoriesPage(
                                      login: u.login,
                                      starredOnly: true,
                                    ),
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

  Widget _buildContributionCard(
    ContributionCalendar cal,
    dynamic s,
    bool isDark,
  ) {
    final green = YumehubColors.openGreen(isDark);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: YumehubColors.elevatedBackground(isDark),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  s.contributions,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: YumehubColors.secondaryText(isDark),
                  ),
                ),
                const Spacer(),
                Text(
                  '${cal.totalContributions}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: green,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final week in cal.weeks)
                    Padding(
                      padding: const EdgeInsets.only(right: 3),
                      child: Column(
                        children: [
                          for (final day in week)
                            Container(
                              width: 10,
                              height: 10,
                              margin: const EdgeInsets.only(bottom: 3),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(2.5),
                                color: day.level == 0
                                    ? YumehubColors.raisedBackground(isDark)
                                    : green.withValues(
                                        alpha: switch (day.level) {
                                          1 => 0.25,
                                          2 => 0.5,
                                          3 => 0.75,
                                          _ => 1.0,
                                        },
                                      ),
                              ),
                            ),
                        ],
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

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.value,
    required this.label,
    required this.onTap,
  });

  final String value;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: YumehubColors.secondaryText(isDark),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class UserListPage extends ConsumerStatefulWidget {
  const UserListPage({
    super.key,
    required this.login,
    required this.following,
  });

  final String login;
  final bool following;

  @override
  ConsumerState<UserListPage> createState() => _UserListPageState();
}

class _UserListPageState extends ConsumerState<UserListPage> {
  List<UserProfile> _users = const [];
  bool _loading = true;
  String? _error;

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
      final list = widget.following
          ? await client.getFollowing(widget.login)
          : await client.getFollowers(widget.login);
      if (mounted) {
        setState(() {
          _users = list;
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
      appBar: AppBar(title: Text(widget.following ? s.following : s.followers)),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorRetryView(
                  message: _error!,
                  retryLabel: s.retry,
                  onRetry: _load,
                )
              : _users.isEmpty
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
                                  size: 34,
                                ),
                                title: u.login,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ProfilePage(login: u.login),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
    );
  }
}
