import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/ui/widgets/empty_scene.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_page_search.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/moe_selection_sheet.dart';

class _Credit {
  _Credit(Map<String, dynamic> item)
    : name = item['name'] as String,
      source = Uri.parse(item['url'] as String),
      license = item['license'] as String?,
      notice = item['notice'] as String,
      version = item['version'] as String?,
      zhUse = item['zh'] as String?,
      enUse = item['en'] as String?;

  final String name, notice;
  final Uri source;
  final String? license, version, zhUse, enUse;

  String subtitle(bool zh) => [
    ?version,
    license ?? (zh ? '多项许可' : 'Multiple licenses'),
    ?(zh ? zhUse : enUse),
  ].join(' · ');

  bool matches(String query) => [
    name,
    source.toString(),
    license,
    version,
    zhUse,
    enUse,
  ].any((value) => value?.toLowerCase().contains(query) ?? false);

  Future<void> open(BuildContext context, bool zh) async {
    if (source.scheme != 'https' ||
        source.host.isEmpty ||
        source.userInfo.isNotEmpty) {
      return;
    }
    try {
      if (await launchUrl(source, mode: LaunchMode.externalApplication)) return;
    } on PlatformException {
      // A browser is not guaranteed on every device.
    } on MissingPluginException {
      // Allow copying on platforms without a launcher too.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(zh ? '无法打开原地址' : 'Could not open source'),
        action: SnackBarAction(
          label: zh ? '复制链接' : 'Copy link',
          onPressed: () =>
              Clipboard.setData(ClipboardData(text: source.toString())),
        ),
      ),
    );
  }
}

typedef _Groups = Map<String, List<_Credit>>;

Future<_Groups> _parseIndex(String text) async {
  final json = jsonDecode(text) as Map<String, dynamic>;
  return json.map(
    (group, items) => MapEntry(
      group,
      (items as List).cast<Map<String, dynamic>>().map(_Credit.new).toList(),
    ),
  );
}

void _registry(BuildContext context) =>
    showLicensePage(context: context, applicationName: 'Yumehub');

class OpenSourcePage extends ConsumerWidget {
  const OpenSourcePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appPreferencesProvider).strings;
    final zh = s.isZh;
    final titles = {
      'projects': zh ? '第三方项目' : 'Third-party projects',
      'assets': zh ? '图标、字体与数据' : 'Icons, fonts and data',
      'direct': zh ? '直接依赖' : 'Direct dependencies',
      'indirect': zh ? '间接依赖' : 'Transitive dependencies',
      'android': zh ? 'Android 原生依赖' : 'Android native dependencies',
    };
    return FutureBuilder<_Groups>(
      future: DefaultAssetBundle.of(
        context,
      ).loadStructuredData('assets/open_source/index.json', _parseIndex),
      builder: (context, snapshot) => MoePageSearch(
        placeholder: zh ? '搜索项目、用途或许可证' : 'Project, use or license',
        closeLabel: s.close,
        builder: (query, open) {
          final filter = query.toLowerCase();
          final groups = snapshot.data ?? const <String, List<_Credit>>{};
          final sections = <Widget>[];
          for (final group in titles.entries) {
            final entries = groups[group.key] ?? const <_Credit>[];
            final results = filter.isEmpty
                ? entries
                : entries.where((item) => item.matches(filter)).toList();
            if (results.isEmpty) continue;
            final heading = group.value;
            final count = results.length;
            sections.add(
              SliverPadding(
                padding: const EdgeInsets.only(bottom: 24),
                sliver: MoeLazyChoices(
                  title: '$heading · $count',
                  count: count,
                  builder: (i) {
                    final item = results[i];
                    final name = item.name;
                    return YumehubListRow(
                      title: name,
                      subtitle: item.subtitle(zh),
                      showChevron: false,
                      onTap: () => item.open(context, zh),
                      trailing: IconButton(
                        tooltip: zh ? '查看 $name 许可证' : 'View $name license',
                        icon: const Icon(LucideIcons.fileText, size: 21),
                        onPressed: () {
                          if (item.notice == 'registry') {
                            return _registry(context);
                          }
                          Navigator.push(
                            context,
                            MoePageRoute(builder: (_) => _NoticePage(item)),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            );
          }
          return MoeRootPage(
            key: ValueKey(query),
            title: zh ? '开源说明' : 'Open source',
            subpage: true,
            onSearch: open,
            slivers: [
              if (filter.isEmpty)
                SliverToBoxAdapter(
                  child: YumehubGroupedSection(
                    margin: const EdgeInsets.only(
                      left: 12,
                      right: 12,
                      bottom: 24,
                    ),
                    footer: zh
                        ? '点击项目打开原地址，点击右侧文档图标离线查看许可。'
                        : 'Tap a project to open its source or the document icon to read its license offline.',
                    children: [
                      YumehubListRow(
                        leading: const Icon(LucideIcons.bookOpen, size: 22),
                        title: zh ? 'Flutter 许可声明' : 'Flutter license notices',
                        subtitle: zh
                            ? '含引擎及其第三方组件'
                            : 'Including the engine and its components',
                        onTap: () => _registry(context),
                      ),
                    ],
                  ),
                ),
              if (snapshot.hasError)
                SliverToBoxAdapter(child: Center(child: Text(s.loadFailed)))
              else if (!snapshot.hasData)
                const SliverToBoxAdapter(
                  child: Center(child: CircularProgressIndicator.adaptive()),
                )
              else if (sections.isEmpty)
                SliverToBoxAdapter(
                  child: SceneMessage(
                    EmptyScene.search,
                    zh ? '没有匹配的项目' : 'No matching projects',
                  ),
                )
              else
                ...sections,
            ],
          );
        },
      ),
    );
  }
}

class _NoticePage extends ConsumerWidget {
  const _NoticePage(this.item);

  final _Credit item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appPreferencesProvider).strings;
    final zh = s.isZh;
    // Load and cache the full texts only when a notice is opened.
    final notices = DefaultAssetBundle.of(context)
        .loadStructuredData<Map<String, String>>(
          'assets/open_source/notices.json',
          (data) async => (jsonDecode(data) as Map).cast<String, String>(),
        );
    return MoeRootPage(
      title: zh ? '许可证' : 'License',
      subpage: true,
      slivers: [
        SliverToBoxAdapter(
          child: YumehubGroupedSection(
            children: [
              YumehubListRow(
                title: item.name,
                subtitle: item.source.toString(),
                showChevron: false,
                trailing: const Icon(LucideIcons.externalLink, size: 20),
                onTap: () => item.open(context, zh),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: FutureBuilder<Map<String, String>>(
              future: notices,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(
                    child: CircularProgressIndicator.adaptive(),
                  );
                }
                final body = snapshot.data?[item.notice];
                if (body == null) return Text(s.loadFailed);
                return SelectableText(
                  body,
                  style: const TextStyle(fontSize: 15, height: 1.48),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
