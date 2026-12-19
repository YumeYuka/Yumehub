import 'package:yumehub/data/api/discovery.dart';
import 'star_lists.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/ui/widgets/moe_page_search.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_selection_sheet.dart';
import 'repository_card.dart';

typedef _Filters = ({String type, String sort, String? language});

class RepositoriesPage extends ConsumerWidget {
  const RepositoriesPage({super.key, this.login, this.starredOnly = false});
  final String? login;
  final bool starredOnly;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(
      authProvider.select((a) => (a.activeLogin, a.session)),
    );
    return _Listing(
      key: ValueKey((account, login, starredOnly)),
      login: login,
      starred: starredOnly,
    );
  }
}

class _Listing extends ConsumerStatefulWidget {
  const _Listing({super.key, required this.login, required this.starred});
  final String? login;
  final bool starred;
  @override
  ConsumerState<_Listing> createState() => _ListingState();
}

class _ListingState extends ConsumerState<_Listing> {
  _Filters filters = (type: 'all', sort: 'updated', language: null);
  StarList? selected;
  final languages = ValueNotifier<Set<String>>({});
  @override
  void dispose() {
    languages.dispose();
    super.dispose();
  }

  Future<void> showFilters() async {
    FocusScope.of(context).unfocus();
    if (widget.starred) {
      final login = widget.login ?? ref.read(authProvider).activeLogin;
      if (login == null) return;
      final result = await showStarLists(context, ref, login, selected);
      if (mounted && result != null) {
        setState(() => selected = result.list);
      }
      return;
    }
    var (type: type, sort: sort, language: language) = filters;
    final s = ref.read(appPreferencesProvider).strings, zh = s.isZh;
    final result = await showMoePanel<_Filters>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => ValueListenableBuilder(
          valueListenable: languages,
          builder: (context, options, _) => MoeSelectionSheet(
            title: zh ? '筛选' : 'Filter',
            saveLabel: s.confirm,
            onSave: () => Navigator.pop(context, (
              type: type,
              sort: sort,
              language: language,
            )),
            sections: (term) {
              final sections = <Widget>[];
              void group(
                String header,
                Map<String, String> values,
                String selected,
                ValueChanged<String> select,
              ) {
                final rows = [
                  for (final e in values.entries)
                    if (e.value.toLowerCase().contains(term))
                      MoeChoiceRow(
                        e.value,
                        selected: selected == e.key,
                        onTap: () => update(() => select(e.key)),
                      ),
                ];
                if (rows.isNotEmpty) {
                  sections.add(
                    YumehubGroupedSection(
                      header: header,
                      dividerIndent: 20,
                      children: rows,
                    ),
                  );
                }
              }

              group(
                zh ? '排序' : 'Sort',
                {
                  'updated': zh ? '最近更新' : 'Recently updated',
                  'stars': zh ? '星标数' : 'Stars',
                  'full_name': zh ? '名称' : 'Name',
                },
                sort,
                (v) => sort = v,
              );
              if (widget.login == null && !widget.starred) {
                group(
                  zh ? '类型' : 'Type',
                  {
                    'all': s.all,
                    'owner': zh ? '我拥有的' : 'Owner',
                    'member': zh ? '我参与的' : 'Member',
                    'public': zh ? '公开' : 'Public',
                    'private': zh ? '私有' : 'Private',
                  },
                  type,
                  (v) => type = v,
                );
              }
              final names = <String>{...options, ?language}.toList()..sort();
              group(
                zh ? '语言' : 'Language',
                {'': s.all, for (final name in names) name: name},
                language ?? '',
                (v) => language = v.isEmpty ? null : v,
              );
              return sections;
            },
          ),
        ),
      ),
    );
    if (mounted && result != null && result != filters) {
      setState(() => filters = result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final type = filters.type;
    final group = selected;
    final revision = widget.starred && group != null
        ? ref.watch(starListsRevision)
        : 0;
    final owner =
        widget.login ?? ref.watch(authProvider.select((a) => a.activeLogin));
    return MoePageSearch(
      placeholder: s.isZh ? '搜索仓库' : 'Search repositories',
      closeLabel: s.close,
      builder: (query, open) => RepositoryCards(
        key: ValueKey((type, group?.id, group?.slug, revision)),
        strings: s,
        title: group?.name ?? (widget.starred ? s.starred : s.repositories),
        query: query,
        sort: filters.sort,
        language: filters.language,
        filtered: type != 'all' || filters.language != null,
        matchDescription: widget.starred || widget.login != null,
        onLanguages: (options) => languages.value = options,
        onSearch: open,
        action: MoeAction(
          LucideIcons.listFilter,
          widget.starred
              ? (s.isZh ? '星标列表' : 'Lists')
              : (s.isZh ? '筛选' : 'Filter'),
          showFilters,
        ),
        load: (cursor) async {
          final client = ref.read(githubClientProvider);
          if (group != null && owner != null) {
            return client.starListItems(owner, group.slug, cursor);
          }
          final page = int.parse(cursor ?? '1');
          final items = await (widget.starred
              ? client.getStarredRepos(widget.login, page: page)
              : widget.login?.isNotEmpty == true
              ? client.getUserRepos(widget.login!, page: page)
              : type == 'all'
              ? client.getMyRepos(page: page)
              : client.getMyReposByType(type, page: page));
          return (
            items: items,
            next: items.length == 30 ? (page + 1).toString() : null,
          );
        },
      ),
    );
  }
}
