import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/api/discovery.dart';
import 'package:yumehub/features/repositories/repository_card.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/moe_selection_sheet.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_page_search.dart';

typedef _Filters = ({
  String period,
  bool updated,
  String? language,
  String? spoken,
});
const _defaults = (
  period: 'daily',
  updated: false,
  language: null,
  spoken: null,
);

class TrendingPage extends ConsumerStatefulWidget {
  const TrendingPage({super.key, this.featured = false});
  final bool featured;
  @override
  ConsumerState<TrendingPage> createState() => _TrendingPageState();
}

class _TrendingPageState extends ConsumerState<TrendingPage> {
  _Filters filters = _defaults;
  DiscoveryLanguages? options;

  Future<void> showFilters() async {
    FocusScope.of(context).unfocus();
    final client = ref.read(githubClientProvider);
    final value = await showMoePanel<_Filters>(
      context: context,
      builder: (_) => _FilterSheet(
        initial: filters,
        featured: widget.featured,
        load: () async => options ??= await client.discoveryLanguages(
          spoken: !widget.featured,
        ),
      ),
    );
    if (mounted && value != null && value != filters) {
      setState(() => filters = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final account = ref.watch(
      authProvider.select((a) => (a.activeLogin, a.session)),
    );
    final featured = widget.featured;
    final applied = filters;
    return MoePageSearch(
      placeholder: s.isZh ? '搜索仓库' : 'Search repositories',
      closeLabel: s.close,
      builder: (query, open) {
        final remoteQuery = featured ? query : '';
        return RepositoryCards(
          key: ValueKey((account, featured, applied, remoteQuery)),
          strings: s,
          title: featured
              ? (s.isZh ? '精选仓库' : 'Featured repositories')
              : s.trending,
          query: featured ? '' : query,
          filtered: query.isNotEmpty || filters != _defaults,
          cover: true,
          onSearch: open,
          action: MoeAction(
            LucideIcons.listFilter,
            s.isZh ? '筛选' : 'Filter',
            showFilters,
          ),
          load: (cursor) async {
            final client = ref.read(githubClientProvider);
            if (featured) {
              return client.featuredRepos(
                query: remoteQuery,
                updated: applied.updated,
                language: applied.language,
                after: cursor,
              );
            }
            return (
              items: await client.trendingRepos(
                period: applied.period,
                language: applied.language,
                spoken: applied.spoken,
              ),
              next: null,
            );
          },
        );
      },
    );
  }
}

class _FilterSheet extends ConsumerStatefulWidget {
  const _FilterSheet({
    required this.initial,
    required this.featured,
    required this.load,
  });
  final _Filters initial;
  final bool featured;
  final Future<DiscoveryLanguages> Function() load;
  @override
  ConsumerState<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<_FilterSheet> {
  late String period = widget.initial.period;
  late String? language = widget.initial.language,
      spoken = widget.initial.spoken;
  late bool updated = widget.initial.updated;
  bool? expanded;
  late Future<DiscoveryLanguages> request = widget.load();

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final zh = s.isZh;
    final groups = {
      false: zh ? '编程语言' : 'Programming language',
      if (!widget.featured) true: zh ? '自然语言' : 'Spoken language',
    };
    return FutureBuilder(
      future: request,
      builder: (context, snapshot) {
        final data = snapshot.data;
        return MoeSelectionSheet(
          title: zh ? '筛选' : 'Filter',
          saveLabel: s.confirm,
          onSave: () => Navigator.pop(context, (
            period: period,
            updated: updated,
            language: language,
            spoken: spoken,
          )),
          sections: (term) {
            bool match(String text) => text.toLowerCase().contains(term);
            final choices = widget.featured
                ? {
                    'stars': zh ? '星标数' : 'Stars',
                    'updated': zh ? '最近更新' : 'Recently updated',
                  }
                : {
                    'daily': s.today,
                    'weekly': s.thisWeek,
                    'monthly': s.thisMonth,
                  };
            final rows = [
              for (final e in choices.entries)
                if (match(e.value))
                  MoeChoiceRow(
                    e.value,
                    selected: widget.featured
                        ? updated == (e.key == 'updated')
                        : period == e.key,
                    onTap: () => setState(() {
                      if (widget.featured) {
                        updated = e.key == 'updated';
                      } else {
                        period = e.key;
                      }
                    }),
                  ),
            ];
            final sections = <Widget>[
              if (rows.isNotEmpty)
                YumehubGroupedSection(
                  header: widget.featured
                      ? (zh ? '排序' : 'Sort')
                      : (zh ? '时间范围' : 'Period'),
                  dividerIndent: 20,
                  children: rows,
                ),
              if (term.isEmpty)
                YumehubGroupedSection(
                  dividerIndent: 20,
                  children: [
                    for (final g in groups.entries)
                      YumehubListRow(
                        title: g.value,
                        trailingText: g.key
                            ? (data?.spoken[spoken] ?? spoken ?? s.all)
                            : language ?? s.all,
                        onTap: () => setState(
                          () => expanded = expanded == g.key ? null : g.key,
                        ),
                      ),
                  ],
                ),
            ];
            for (final g in groups.entries) {
              if (term.isEmpty && expanded != g.key) continue;
              final values = <String, String>{
                '': s.all,
                if (g.key)
                  ...?data?.spoken
                else
                  for (final name in data?.programming ?? const <String>[])
                    name: name,
              };
              final visible = values.entries
                  .where(
                    (e) => match(e.key) || match(e.value) || match(g.value),
                  )
                  .toList();
              if (visible.isEmpty) continue;
              visible.sort(
                (a, b) => a.key == b.key
                    ? 0
                    : a.key.isEmpty
                    ? -1
                    : b.key.isEmpty
                    ? 1
                    : a.value.compareTo(b.value),
              );
              sections.add(
                MoeLazyChoices(
                  title: g.value,
                  count: visible.length,
                  builder: (i) {
                    final e = visible[i];
                    return MoeChoiceRow(
                      e.value,
                      selected: ((g.key ? spoken : language) ?? '') == e.key,
                      onTap: () => setState(() {
                        final next = e.key.isEmpty ? null : e.key;
                        if (g.key) {
                          spoken = next;
                        } else {
                          language = next;
                        }
                      }),
                    );
                  },
                ),
              );
            }
            if (snapshot.hasError) {
              sections.add(
                YumehubGroupedSection(
                  children: [
                    YumehubListRow(
                      title: zh ? '重试加载语言' : 'Retry languages',
                      onTap: () {
                        final retry = widget.load();
                        setState(() {
                          request = retry;
                        });
                      },
                    ),
                  ],
                ),
              );
            } else if (data == null && (expanded != null || term.isNotEmpty)) {
              sections.add(const SkeletonRow(subtitle: false));
            }
            return sections;
          },
        );
      },
    );
  }
}
