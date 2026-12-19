import 'accent_picker.dart';
import 'open_source_page.dart';
import 'package:yumehub/ui/widgets/moe_slider.dart';
import 'package:yumehub/ui/widgets/moe_switch.dart';
import 'package:yumehub/ui/widgets/moe_menu.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/files/device.dart';
import 'package:yumehub/core/locale/app_strings.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/features/markdown/documents.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});
  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  String directory = 'Download/Yumehub';
  @override
  void initState() {
    super.initState();
    folder('directory');
  }

  Future<void> folder(String method) async {
    try {
      final name = await DeviceFiles.directory(method);
      if (mounted) setState(() => directory = name);
    } catch (_) {
      if (mounted && method != 'directory') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ref.read(appPreferencesProvider).strings.loadFailed),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(appPreferencesProvider),
        n = ref.read(appPreferencesProvider.notifier),
        s = prefs.strings,
        zh = s.isZh;
    final accent = prefs.accentColor;
    final selectorColor = YumehubColors.readableForeground(
      accent,
      YumehubColors.elevatedBackground(
        Theme.of(context).brightness == Brightness.dark,
      ),
      Theme.of(context).colorScheme.onSurface,
    );
    Widget icon(IconData data) => Icon(data, color: accent, size: 22);
    Widget selector(String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            color: selectorColor,
            fontSize: 17,
            letterSpacing: -.35,
          ),
        ),
        const SizedBox(width: 5),
        Icon(LucideIcons.chevronsUpDown, size: 15, color: selectorColor),
      ],
    );
    Widget menu<T>(
      String title,
      IconData symbol,
      T selected,
      Map<T, String> choices,
      ValueChanged<T> update,
    ) => MoeMenuButton<T>(
      tooltip: title,
      entries: [
        for (final entry in choices.entries)
          MoeMenuEntry(
            value: entry.key,
            title: entry.value,
            checked: entry.key == selected,
          ),
      ],
      onSelected: update,
      child: YumehubListRow(
        leading: icon(symbol),
        title: title,
        showChevron: false,
        trailing: selector(choices[selected]!),
      ),
    );
    Widget toggle(
      String title,
      String hint,
      IconData? symbol,
      bool value,
      ValueChanged<bool> update, {
      bool enabled = true,
    }) => Opacity(
      opacity: enabled ? 1 : .36,
      child: YumehubListRow(
        leading: symbol == null ? null : icon(symbol),
        title: title,
        subtitle: hint,
        showChevron: false,
        onTap: enabled ? () => update(!value) : null,
        trailing: MoeSwitch(
          activeTrackColor: accent,
          value: value,
          onChanged: enabled ? update : null,
        ),
      ),
    );
    Widget group(String label, List<Widget> rows) => Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: YumehubGroupedSection(
        header: label,
        dividerIndent: 46,
        children: rows,
      ),
    );
    final colorLabel = zh ? '强调色' : 'Accent color';
    final custom = accent.toARGB32() != kAccentPalette.first.toARGB32();
    void pickAccent() =>
        showMoeSheet(context, const AccentPicker(), preferredHeight: 657);
    final offline = zh ? '离线文档' : 'Offline documents';
    final glass = !prefs.reduceTransparency;
    return MoeRootPage(
      subpage: true,
      title: s.settings,
      slivers: [
        SliverList.list(
          children: [
            group(s.appearance, [
              menu(
                zh ? '应用语言' : 'App language',
                LucideIcons.globe,
                prefs.language,
                {
                  AppLanguage.system: s.themeSystem,
                  AppLanguage.zhHans: '简体中文',
                  AppLanguage.en: 'English',
                },
                n.setLanguage,
              ),
              menu(
                zh ? '主题' : 'Theme',
                switch (prefs.themeMode) {
                  AppThemeMode.system => LucideIcons.contrast,
                  AppThemeMode.light => LucideIcons.sun,
                  AppThemeMode.dark => LucideIcons.moon,
                },
                prefs.themeMode,
                {
                  AppThemeMode.system: s.themeSystem,
                  AppThemeMode.light: s.themeLight,
                  AppThemeMode.dark: s.themeDark,
                },
                n.setThemeMode,
              ),
            ]),
            group(colorLabel, [
              YumehubListRow(
                title: colorLabel,
                leading: icon(LucideIcons.palette),
                showChevron: false,
                onTap: pickAccent,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: accent,
                        border: Border.all(
                          color: Theme.of(context).dividerColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    MoeMenuButton<bool>(
                      tooltip: colorLabel,
                      entries: [
                        MoeMenuEntry(
                          value: false,
                          title: zh ? '默认' : 'Default',
                          checked: !custom,
                        ),
                        MoeMenuEntry(
                          value: true,
                          title: zh ? '自定义' : 'Custom',
                          checked: custom,
                        ),
                      ],
                      onSelected: (chosen) {
                        if (chosen) {
                          pickAccent();
                        } else {
                          n.setAccentIndex(0);
                        }
                      },
                      child: SizedBox(
                        height: 44,
                        child: selector(
                          custom
                              ? (zh ? '自定义' : 'Custom')
                              : (zh ? '默认' : 'Default'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ]),
            if (Platform.isAndroid)
              group(zh ? '下载' : 'Downloads', [
                YumehubListRow(
                  title: zh ? '下载目录' : 'Download folder',
                  subtitle: directory,
                  leading: icon(LucideIcons.folder),
                  onTap: () => showCupertinoModalPopup<void>(
                    context: context,
                    builder: (c) => CupertinoActionSheet(
                      actions: [
                        for (final entry in {
                          'chooseDirectory': zh ? '选择目录' : 'Choose folder',
                          'resetDirectory': zh
                              ? '恢复默认目录'
                              : 'Restore default folder',
                        }.entries)
                          CupertinoActionSheetAction(
                            onPressed: () {
                              Navigator.pop(c);
                              folder(entry.key);
                            },
                            child: Text(entry.value),
                          ),
                      ],
                      cancelButton: CupertinoActionSheetAction(
                        onPressed: () => Navigator.pop(c),
                        child: Text(s.cancel),
                      ),
                    ),
                  ),
                ),
              ]),
            group(offline, [
              YumehubListRow(
                title: offline,
                leading: icon(LucideIcons.bookOpen),
                onTap: () => Navigator.push(
                  context,
                  MoePageRoute(builder: (_) => const OfflineLibrary()),
                ),
              ),
            ]),
            group(zh ? '界面' : 'Interface', [
              toggle(
                zh ? '固定底栏' : 'Pin bottom bar',
                zh
                    ? '滚动时保持底部导航栏展开'
                    : 'Keep the bottom bar expanded while scrolling',
                LucideIcons.panelBottom,
                prefs.keepBar,
                n.setKeepBar,
              ),
              toggle(
                zh ? '液态玻璃' : 'Liquid glass',
                zh ? '玻璃表面的折射与高光效果' : 'Glass surface and highlights',
                LucideIcons.droplets,
                prefs.liquidGlass,
                n.setLiquidGlass,
                enabled: glass,
              ),
              if (Platform.isAndroid)
                toggle(
                  zh ? 'HDR 高光' : 'HDR highlights',
                  zh ? '仅支持 HDR 的屏幕生效' : 'Requires an HDR display',
                  LucideIcons.sun,
                  prefs.hdr,
                  n.setHdr,
                  enabled: glass && prefs.liquidGlass,
                ),
              toggle(
                zh ? '降低透明度' : 'Reduce transparency',
                zh ? '用纯色替代毛玻璃' : 'Replace blur with solid colors',
                LucideIcons.contrast,
                prefs.reduceTransparency,
                n.setReduceTransparency,
              ),
              toggle(
                zh ? '顶栏渐进模糊' : 'Top bar progressive blur',
                glass
                    ? (zh ? '默认关闭' : 'Off by default')
                    : (zh ? '降低透明度已开启' : 'Reduce transparency is enabled'),
                LucideIcons.panelTop,
                prefs.topBlur,
                n.setTopBlur,
                enabled: glass,
              ),
            ]),
            if (Platform.isAndroid) ...[
              group(zh ? '导航' : 'Navigation', [
                toggle(
                  zh ? '预测返回手势' : 'Predictive back',
                  zh ? '适用于支持预测返回的设备' : 'On supported devices',
                  null,
                  prefs.predictiveBack,
                  n.setPredictiveBack,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              zh ? '预测返回幅度' : 'Back progress',
                              style: const TextStyle(
                                fontSize: 17,
                                height: 22 / 17,
                                letterSpacing: -.43,
                              ),
                            ),
                          ),
                          Text(
                            '${(prefs.backProgress * 100).toInt()}%',
                            style: TextStyle(
                              fontSize: 17,
                              height: 22 / 17,
                              letterSpacing: -.43,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      MoeSlider(
                        label: zh ? '预测返回幅度' : 'Back progress',
                        color: accent,
                        min: .01,
                        value: prefs.backProgress.clamp(.01, 1),
                        onChanged: prefs.predictiveBack
                            ? n.setBackProgress
                            : null,
                        semanticFormatterCallback: (v) =>
                            '${(v * 100).toInt()}%',
                      ),
                    ],
                  ),
                ),
              ]),
              group(zh ? '链接关联' : 'Links', [
                YumehubListRow(
                  title: zh ? '关联链接' : 'Open supported links',
                  leading: icon(LucideIcons.link),
                  onTap: () async {
                    try {
                      await DeviceFiles.channel.invokeMethod('linkSettings');
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(s.loadFailed)));
                      }
                    }
                  },
                ),
              ]),
            ],
            group(zh ? '诊断' : 'Diagnostics', [
              toggle(
                zh ? 'FPS 显示' : 'FPS counter',
                zh ? '在右上角显示帧率与 1% Low' : 'Show frame rate and 1% low',
                LucideIcons.activity,
                prefs.fpsCounter,
                n.setFpsCounter,
              ),
            ]),
            group(zh ? '关于' : 'About', [
              YumehubListRow(
                title: zh ? '开源说明' : 'Open source',
                subtitle: zh
                    ? '第三方项目、资源与许可证'
                    : 'Third-party projects, assets and licenses',
                leading: icon(LucideIcons.bookOpen),
                onTap: () => Navigator.push(
                  context,
                  MoePageRoute(builder: (_) => const OpenSourcePage()),
                ),
              ),
            ]),
            group(zh ? '账户操作' : 'Account actions', [
              YumehubListRow(
                title: s.signOut,
                titleColor: YumehubColors.errorColor(
                  Theme.of(context).brightness == Brightness.dark,
                ),
                onTap: () async {
                  final ok = await showCupertinoDialog<bool>(
                    context: context,
                    builder: (c) => CupertinoAlertDialog(
                      title: Text(zh ? '退出登录？' : 'Sign out?'),
                      content: Text(
                        zh
                            ? '再次使用此账号需要重新登录。'
                            : 'You will need to sign in again.',
                      ),
                      actions: [
                        CupertinoDialogAction(
                          onPressed: () => Navigator.pop(c, false),
                          child: Text(s.cancel),
                        ),
                        CupertinoDialogAction(
                          isDestructiveAction: true,
                          onPressed: () => Navigator.pop(c, true),
                          child: Text(s.signOut),
                        ),
                      ],
                    ),
                  );
                  if (ok == true && mounted) {
                    await ref.read(authProvider.notifier).signOutActive();
                  }
                },
              ),
            ]),
          ],
        ),
      ],
    );
  }
}
