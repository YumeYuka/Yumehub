import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_switch.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

bool validProfileUrl(String input) {
  final uri = Uri.tryParse(input);
  return uri != null &&
      ['http', 'https'].contains(uri.scheme) &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      !input.contains(RegExp(r'\s'));
}

Future<bool> confirmProfileChange(
  BuildContext context,
  String title,
  String confirm,
  String cancel,
) async =>
    await showCupertinoDialog<bool>(
      context: context,
      builder: (c) => CupertinoAlertDialog(
        title: Text(title),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(c, false),
            child: Text(cancel),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(c, true),
            child: Text(confirm),
          ),
        ],
      ),
    ) ??
    false;

class EditProfilePage extends ConsumerStatefulWidget {
  const EditProfilePage(this.initial, {super.key});
  final UserProfile? initial;
  @override
  ConsumerState<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends ConsumerState<EditProfilePage> {
  UserProfile? user;
  final fields = List.generate(7, (_) => TextEditingController());
  late List<String> original;
  bool hireable = false, loading = false, saving = false;
  String? error;
  List<String> get draft => fields.map((f) => f.text.trim()).toList();
  bool get changed =>
      user != null &&
      (hireable != user!.hireable ||
          fields.indexed.any((e) => e.$2.text.trim() != original[e.$1]));
  @override
  void initState() {
    super.initState();
    if (widget.initial == null) {
      load();
    } else {
      populate(widget.initial!);
    }
  }

  void populate(UserProfile u) {
    user = u;
    hireable = u.hireable;
    original = [
      u.name,
      u.bio,
      u.company,
      u.location,
      u.blog,
      u.twitterUsername,
      u.email,
    ].map((v) => v?.trim() ?? '').toList();
    for (final (i, f) in fields.indexed) {
      f.text = original[i];
    }
  }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      final u = await ref.read(githubClientProvider).getCurrentUser();
      if (mounted) setState(() => populate(u));
    } catch (_) {
      if (mounted) setState(() => user = null);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    for (final f in fields) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> close() async {
    final s = ref.read(appPreferencesProvider).strings, zh = s.isZh;
    if (saving) return;
    if (changed &&
        !await confirmProfileChange(
          context,
          zh ? '放弃修改？' : 'Discard changes?',
          zh ? '放弃修改' : 'Discard',
          s.cancel,
        )) {
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  String? validate(bool zh) {
    final d = draft;
    if (d[1].characters.length > 160) {
      return zh ? '个人简介不能超过 160 个字符' : 'Bio is limited to 160 characters';
    }
    if (d[4].isNotEmpty && !validProfileUrl(d[4])) {
      return zh ? '请输入有效的网站地址' : 'Enter a valid website';
    }
    if (d[5].isNotEmpty && !RegExp(r'^\w{1,15}$').hasMatch(d[5])) {
      return zh ? '用户名限 1–15 个英文字母、数字或下划线' : 'Invalid username';
    }
    if (d[6].isNotEmpty &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(d[6])) {
      return zh ? '请输入有效的邮箱地址' : 'Enter a valid email';
    }
    return null;
  }

  Future<void> save(bool zh) async {
    final invalid = validate(zh);
    if (invalid != null) {
      setState(() => error = invalid);
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final current = draft;
    String? diff(int i) => current[i] == original[i] ? null : current[i];
    try {
      final updated = await ref
          .read(githubClientProvider)
          .updateProfile(
            name: diff(0),
            bio: diff(1),
            company: diff(2),
            location: diff(3),
            blog: diff(4),
            twitter: diff(5),
            email: diff(6),
            hireable: hireable == user!.hireable ? null : hireable,
          );
      if (!mounted) return;
      final emailFailed =
          diff(6) != null && current[6] != (updated.email ?? '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            emailFailed
                ? (zh
                      ? 'GitHub 未更改公开邮箱，请检查邮箱验证和隐私设置。'
                      : 'Public email unchanged. Check privacy and verification.')
                : (zh ? '个人资料已保存' : 'Profile saved'),
          ),
        ),
      );
      Navigator.pop(context, updated);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = switch (e is DioException ? e.response?.statusCode : null) {
            403 =>
              zh
                  ? '当前账号无权修改资料，请在 GitHub 网页上编辑。'
                  : 'Permission denied. Edit on GitHub.',
            422 =>
              zh
                  ? 'GitHub 未接受这些修改，请检查填写的信息和公开邮箱。'
                  : 'GitHub rejected the profile changes.',
            _ =>
              zh ? '保存失败，草稿已保留，请稍后重试。' : 'Failed to save. Your draft was kept.',
          };
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    final labels = zh
        ? ['显示名称', '个人简介', '公司', '地点', '个人网站', 'X（Twitter）用户名', '公开邮箱']
        : [
            'Display name',
            'Bio',
            'Company',
            'Location',
            'Website',
            'X (Twitter) username',
            'Public email',
          ];
    final muted = TextStyle(
      fontSize: 12,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    Widget field(int index) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(labels[index], style: muted)),
              if (index == 1)
                Text(
                  '${fields[index].text.characters.length} / 160',
                  style: muted,
                ),
            ],
          ),
          TextField(
            key: ValueKey('profile-$index'),
            controller: fields[index],
            enabled: !saving,
            onChanged: (_) => setState(() => error = null),
            maxLines: index == 1 ? 4 : 1,
            minLines: index == 1 ? 2 : 1,
            keyboardType: switch (index) {
              1 => TextInputType.multiline,
              4 => TextInputType.url,
              6 => TextInputType.emailAddress,
              _ => TextInputType.text,
            },
            style: const TextStyle(fontSize: 15),
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(vertical: 7),
            ),
          ),
        ],
      ),
    );
    const space = SizedBox(height: 11);
    return PopScope(
      canPop: !changed && !saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) close();
      },
      child: MoeRootPage(
        subpage: true,
        gap: 0,
        title: zh ? '编辑信息' : 'Edit profile',
        onBack: close,
        action: saving
            ? const SizedBox.square(
                dimension: 44,
                child: CupertinoActivityIndicator(),
              )
            : MoeAction(
                LucideIcons.check,
                s.save,
                changed ? () => save(zh) : null,
              ),
        slivers: [
          SliverList.list(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(26, 0, 26, 16),
                child: Text(
                  '@${ref.read(authProvider).activeLogin}',
                  style: muted,
                ),
              ),
              if (loading)
                const SkeletonRows(count: 5, size: 20)
              else if (user == null)
                ErrorRetryView(
                  message: s.loadFailed,
                  retryLabel: s.retry,
                  onRetry: load,
                )
              else ...[
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                YumehubGroupedSection(
                  dividerIndent: 16,
                  children: [field(0), field(1)],
                ),
                space,
                YumehubGroupedSection(
                  dividerIndent: 16,
                  children: [
                    field(2),
                    field(3),
                    YumehubListRow(
                      title: zh ? '接受工作机会' : 'Available for hire',
                      showChevron: false,
                      trailing: MoeSwitch(
                        value: hireable,
                        activeTrackColor: Theme.of(context).colorScheme.primary,
                        onChanged: saving
                            ? null
                            : (v) => setState(() => hireable = v),
                      ),
                    ),
                  ],
                ),
                space,
                YumehubGroupedSection(
                  dividerIndent: 16,
                  footer: zh
                      ? '仅填写愿意公开的已验证邮箱。GitHub 的邮箱隐私设置仍然生效。'
                      : 'Only use a verified email you want to make public. GitHub privacy settings apply.',
                  children: [field(4), field(5), field(6)],
                ),
                space,
                YumehubGroupedSection(
                  children: [
                    YumehubListRow(
                      title: zh ? '社交链接' : 'Social links',
                      onTap: () => Navigator.push(
                        context,
                        MoePageRoute(builder: (_) => const SocialLinksPage()),
                      ),
                    ),
                  ],
                ),
                space,
              ],
              YumehubGroupedSection(
                children: [
                  YumehubListRow(
                    title: zh ? '在 GitHub 网页上编辑' : 'Edit on GitHub',
                    onTap: () => launchUrl(
                      Uri.https('github.com', '/settings/profile'),
                      mode: LaunchMode.externalApplication,
                    ),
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

class SocialLinksPage extends ConsumerStatefulWidget {
  const SocialLinksPage({super.key});
  @override
  ConsumerState<SocialLinksPage> createState() => _SocialLinksPageState();
}

class _SocialLinksPageState extends ConsumerState<SocialLinksPage> {
  final input = TextEditingController();
  List<String>? links;
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    sync();
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> sync({String? url, bool add = true}) async {
    final s = ref.read(appPreferencesProvider).strings, zh = s.isZh;
    if (busy) return;
    if (url != null && add) {
      if (!validProfileUrl(url) || links!.length >= 4) {
        setState(() => error = zh ? '请输入有效的网站地址' : 'Enter a valid URL');
        return;
      }
      if (links!.contains(url)) {
        setState(() => error = zh ? '该链接已在个人资料中' : 'Link already in profile');
        return;
      }
    }
    if (!add &&
        !await confirmProfileChange(
          context,
          zh ? '从公开资料移除此链接？' : 'Remove this public link?',
          s.delete,
          s.cancel,
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    final api = ref.read(githubClientProvider);
    try {
      if (url != null) await api.changeSocialLink(url, add: add);
      final result = await api.socialLinks();
      if (mounted) {
        setState(() {
          links = result;
          if (url != null && result.contains(url) != add) {
            error = zh
                ? '无法确认更改结果，请重新加载链接后核对。'
                : 'Could not confirm the change. Reload to check.';
          } else if (add) {
            input.clear();
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = url == null
              ? s.loadFailed
              : (zh
                    ? '无法确认更改结果，请重新加载链接后核对。'
                    : 'Unable to confirm change. Reload to check.'),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    return MoeRootPage(
      subpage: true,
      title: zh ? '社交链接' : 'Social links',
      onRefresh: sync,
      slivers: [
        SliverList.list(
          children: [
            if (links != null)
              YumehubGroupedSection(
                footer: zh
                    ? '最多可公开 4 个链接。添加或移除后立即生效，不影响其他资料草稿。'
                    : 'Up to 4 links. Changes take effect immediately.',
                children: [
                  for (final link in links!)
                    YumehubListRow(
                      title: link,
                      trailing: IconButton(
                        tooltip: s.delete,
                        onPressed: busy
                            ? null
                            : () => sync(url: link, add: false),
                        icon: Icon(
                          LucideIcons.circleMinus,
                          color: YumehubColors.errorColor(
                            Theme.of(context).brightness == Brightness.dark,
                          ),
                        ),
                      ),
                    ),
                  if (links!.length < 4)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: TextField(
                        controller: input,
                        enabled: !busy,
                        keyboardType: TextInputType.url,
                        decoration: InputDecoration(
                          hintText: zh ? '个人主页链接' : 'Profile URL',
                          suffixIcon: IconButton(
                            tooltip: zh ? '添加链接' : 'Add link',
                            onPressed: () => sync(url: input.text.trim()),
                            icon: const Icon(LucideIcons.circlePlus),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            if (busy && links == null)
              const SkeletonRows(count: 3, subtitle: false, size: 20)
            else if (busy)
              const CupertinoActivityIndicator()
            else if (error != null)
              ErrorRetryView(
                message: error!,
                retryLabel: s.retry,
                onRetry: sync,
              ),
          ],
        ),
      ],
    );
  }
}
