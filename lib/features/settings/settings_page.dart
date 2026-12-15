import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/locale/app_strings.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/features/auth/login_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(appPreferencesProvider);
    final auth = ref.watch(authProvider);
    final s = prefs.strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(title: Text(s.settings)),
      body: ListView(
        padding: const EdgeInsets.only(top: 12, bottom: 40),
        children: [
          YumehubGroupedSection(
            header: s.accounts,
            children: [
              for (final acc in auth.accounts)
                YumehubListRow(
                  leading: UserAvatar(
                    url: acc.avatarUrl,
                    name: acc.login,
                    size: 32,
                  ),
                  title: acc.login,
                  subtitle: acc.name,
                  trailing: acc.login == auth.activeLogin
                      ? Icon(
                          CupertinoIcons.check_mark,
                          size: 18,
                          color: Theme.of(context).colorScheme.primary,
                        )
                      : null,
                  showChevron: false,
                  onTap: () =>
                      ref.read(authProvider.notifier).switchAccount(acc.login),
                ),
              YumehubListRow(
                leading: const YumehubIconBadge(
                  icon: CupertinoIcons.person_add,
                  color: Color(0xFF007AFF),
                ),
                title: s.addAccount,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const LoginPage(isAddingAccount: true),
                  ),
                ),
              ),
              YumehubListRow(
                leading: YumehubIconBadge(
                  icon: CupertinoIcons.square_arrow_left,
                  color: YumehubColors.errorColor(isDark),
                ),
                title: s.signOut,
                titleColor: YumehubColors.errorColor(isDark),
                showChevron: false,
                onTap: () {
                  ref.read(authProvider.notifier).signOutActive();
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
              ),
            ],
          ),
          const SizedBox(height: 20),
          YumehubGroupedSection(
            header: s.appearance,
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.themeMode,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoSlidingSegmentedControl<AppThemeMode>(
                        groupValue: prefs.themeMode,
                        children: {
                          AppThemeMode.system: Text(s.themeSystem),
                          AppThemeMode.light: Text(s.themeLight),
                          AppThemeMode.dark: Text(s.themeDark),
                        },
                        onValueChanged: (mode) {
                          if (mode != null) {
                            ref
                                .read(appPreferencesProvider.notifier)
                                .setThemeMode(mode);
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.accentColor,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      children: [
                        for (var i = 0; i < kAccentPalette.length; i++)
                          GestureDetector(
                            onTap: () => ref
                                .read(appPreferencesProvider.notifier)
                                .setAccentIndex(i),
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: kAccentPalette[i],
                                shape: BoxShape.circle,
                                border: i == prefs.accentIndex
                                    ? Border.all(
                                        color: isDark
                                            ? Colors.white
                                            : Colors.black,
                                        width: 2.5,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          YumehubGroupedSection(
            header: s.language,
            children: [
              YumehubListRow(
                title: '简体中文',
                trailing: prefs.language == AppLanguage.zhHans
                    ? Icon(
                        CupertinoIcons.check_mark,
                        size: 18,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
                showChevron: false,
                onTap: () => ref
                    .read(appPreferencesProvider.notifier)
                    .setLanguage(AppLanguage.zhHans),
              ),
              YumehubListRow(
                title: 'English',
                trailing: prefs.language == AppLanguage.en
                    ? Icon(
                        CupertinoIcons.check_mark,
                        size: 18,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
                showChevron: false,
                onTap: () => ref
                    .read(appPreferencesProvider.notifier)
                    .setLanguage(AppLanguage.en),
              ),
            ],
          ),
          const SizedBox(height: 20),
          YumehubGroupedSection(
            header: s.about,
            children: [
              const YumehubListRow(
                title: 'Yumehub Flutter',
                trailingText: '1.0.0',
                showChevron: false,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
