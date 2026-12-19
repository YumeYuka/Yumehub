import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/api/discovery.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/moe_selection_sheet.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';

// Null result = dismissed; a non-null result with no list restores all stars.
typedef StarChoice = ({StarList? list, bool create});
Future<StarChoice?> showStarLists(
  BuildContext context,
  WidgetRef ref,
  String login,
  StarList? selected,
) async {
  final account = ref.read(authProvider);
  final self = login.toLowerCase() == account.activeLogin?.toLowerCase();
  final result = await showMoePanel<StarChoice>(
    context: context,
    builder: (_) => _StarPicker(
      login: login,
      session: account.session,
      self: self,
      selected: selected,
    ),
  );
  if (!context.mounted ||
      result == null ||
      account.session != ref.read(authProvider).session) {
    return null;
  }
  if (!result.create) return result;
  if (!self) return null;
  final created = await showMoePanel<StarList>(
    context: context,
    enableDrag: false,
    builder: (_) => _NewList(login, account.session),
  );
  return created == null ? null : (list: created, create: false);
}

class _StarPicker extends ConsumerStatefulWidget {
  const _StarPicker({
    required this.login,
    required this.session,
    required this.self,
    required this.selected,
  });
  final String login;
  final int session;
  final bool self;
  final StarList? selected;
  @override
  ConsumerState<_StarPicker> createState() => _StarPickerState();
}

class _StarPickerState extends ConsumerState<_StarPicker> {
  late StarList? draft = widget.selected;
  late Future<List<StarList>> request = fetch();
  Future<List<StarList>> fetch() =>
      ref.read(githubClientProvider).starLists(widget.login);
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    if (ref.watch(authProvider.select((a) => a.session)) != widget.session) {
      return const SizedBox.shrink();
    }
    return FutureBuilder(
      future: request,
      builder: (context, snapshot) {
        final lists = snapshot.data ?? const <StarList>[];
        final valid =
            draft == null ||
            draft?.id == widget.selected?.id ||
            lists.any((e) => e.id == draft?.id);
        return MoeSelectionSheet(
          title: zh ? '星标列表' : 'Lists',
          saveLabel: s.confirm,
          onSave: valid
              ? () => Navigator.pop<StarChoice>(context, (
                  list: draft,
                  create: false,
                ))
              : null,
          sections: (term) {
            final matches = lists
                .where(
                  (e) =>
                      e.name.toLowerCase().contains(term) ||
                      e.description.toLowerCase().contains(term),
                )
                .toList();
            return [
              YumehubGroupedSection(
                children: [
                  YumehubListRow(
                    title: s.starred,
                    leading: const Icon(LucideIcons.listCheck, size: 20),
                    showChevron: false,
                    trailing: draft == null
                        ? const Icon(LucideIcons.check, size: 20)
                        : null,
                    onTap: () => setState(() => draft = null),
                  ),
                  if (widget.self)
                    YumehubListRow(
                      title: zh ? '新建列表' : 'New list',
                      leading: const Icon(LucideIcons.circlePlus, size: 20),
                      showChevron: false,
                      onTap: () => Navigator.pop<StarChoice>(context, (
                        list: null,
                        create: true,
                      )),
                    ),
                ],
              ),
              if (snapshot.hasError)
                YumehubGroupedSection(
                  children: [
                    YumehubListRow(
                      title: s.retry,
                      showChevron: false,
                      onTap: () {
                        final retry = fetch();
                        setState(() {
                          request = retry;
                        });
                      },
                    ),
                  ],
                )
              else if (snapshot.connectionState != ConnectionState.done)
                const SkeletonRows(count: 2, subtitle: false)
              else if (matches.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Center(
                    child: Text(
                      term.isEmpty
                          ? s.noData
                          : zh
                          ? '没有匹配的列表'
                          : 'No matching lists',
                    ),
                  ),
                )
              else
                MoeLazyChoices(
                  title: zh ? '列表' : 'Lists',
                  count: matches.length,
                  builder: (i) {
                    final item = matches[i];
                    return YumehubListRow(
                      title: item.name,
                      subtitle: item.description.isEmpty
                          ? null
                          : item.description,
                      leading: item.isPrivate
                          ? const Icon(LucideIcons.lock, size: 18)
                          : null,
                      showChevron: false,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(item.count.toString()),
                          if (draft?.id == item.id)
                            const Padding(
                              padding: EdgeInsets.only(left: 8),
                              child: Icon(LucideIcons.check, size: 20),
                            ),
                        ],
                      ),
                      onTap: () => setState(() => draft = item),
                    );
                  },
                ),
            ];
          },
        );
      },
    );
  }
}

class _NewList extends ConsumerStatefulWidget {
  const _NewList(this.login, this.session);
  final String login;
  final int session;
  @override
  ConsumerState<_NewList> createState() => _NewListState();
}

class _NewListState extends ConsumerState<_NewList> {
  String name = '';
  bool busy = false, uncertain = false;
  Future<void> submit() async {
    final auth = ref.read(authProvider);
    if (busy ||
        uncertain ||
        name.trim().isEmpty ||
        auth.session != widget.session ||
        auth.activeLogin?.toLowerCase() != widget.login.toLowerCase()) {
      return;
    }
    setState(() => busy = true);
    try {
      final created = await ref.read(githubClientProvider).createStarList(name);
      if (mounted &&
          ModalRoute.isCurrentOf(context) == true &&
          ref.read(authProvider).session == widget.session) {
        Navigator.pop(context, created);
      }
    } catch (_) {
      // A transport failure does not prove that the mutation never reached GitHub.
      if (mounted) {
        setState(() {
          busy = false;
          uncertain = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    final current =
        ref.watch(authProvider.select((a) => a.session)) == widget.session;
    final title = zh ? '新建列表' : 'New list';
    final enabled = current && !busy && !uncertain;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MoeSheetHeader(
                title,
                onSave: enabled && name.trim().isNotEmpty ? submit : null,
                saveLabel: zh ? '创建公开列表' : 'Create public list',
              ),
              YumehubGroupedSection(
                header: zh ? '列表名称' : 'List name',
                footer: zh
                    ? '此列表将在 GitHub 上公开。'
                    : 'This list will be public on GitHub.',
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 6,
                    ),
                    child: TextField(
                      autofocus: true,
                      enabled: enabled,
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: zh ? '输入名称' : 'Enter a name',
                      ),
                      onChanged: (value) => setState(() => name = value),
                    ),
                  ),
                ],
              ),
              if (busy || uncertain)
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    busy
                        ? s.loading
                        : zh
                        ? '无法确认创建结果，请先关闭并重新查看列表，避免重复创建。'
                        : 'Creation not confirmed. Close and check your lists before trying again.',
                  ),
                ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

/// Only a successful, verified save invalidates the underlying starred group.
final starListsRevision = StateProvider.autoDispose<int>((_) => 0);

class RepositoryListsSheet extends ConsumerStatefulWidget {
  const RepositoryListsSheet({
    super.key,
    required this.owner,
    required this.name,
  });
  final String owner, name;
  @override
  ConsumerState<RepositoryListsSheet> createState() =>
      _RepositoryListsSheetState();
}

class _RepositoryListsSheetState extends ConsumerState<RepositoryListsSheet> {
  late final AuthState account;
  List<StarList> groups = [];
  Set<String> initial = {}, selected = {};
  String? id;
  bool loading = false, failed = false, busy = false, uncertain = false;
  bool current(AuthState auth) =>
      account.activeLogin == auth.activeLogin &&
      account.session == auth.session;
  bool get valid => mounted && current(ref.read(authProvider));
  @override
  void initState() {
    super.initState();
    account = ref.read(authProvider);
    load();
  }

  Future<void> load() async {
    final login = account.activeLogin;
    if (login == null || !valid || loading || busy) return;
    setState(() {
      loading = true;
      failed = false;
      uncertain = false;
    });
    try {
      final api = ref.read(githubClientProvider);
      final (catalog, membership) = await (
        api.starLists(login),
        api.repositoryMemberships(widget.owner, widget.name),
      ).wait;
      if (!valid) return;
      groups = catalog;
      id = membership.id;
      initial = membership.lists;
      selected = Set.of(initial);
    } catch (_) {
      if (valid) {
        failed = true;
      }
    } finally {
      if (valid) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> save() async {
    if (!valid || loading || failed || busy || uncertain || id == null) return;
    if (setEquals(initial, selected)) {
      Navigator.pop(context);
      return;
    }
    setState(() => busy = true);
    try {
      final api = ref.read(githubClientProvider);
      // Rebase only edited memberships on the latest server snapshot. A list
      // added elsewhere while this sheet was open must not be removed.
      final latest = await api.repositoryMemberships(widget.owner, widget.name);
      if (!mounted || !valid || ModalRoute.isCurrentOf(context) != true) return;
      if (latest.id != id) throw StateError('Repository changed');
      final merged = latest.lists.difference(initial.difference(selected))
        ..addAll(selected.difference(initial));
      if (!setEquals(latest.lists, merged)) {
        await api.saveMemberships(widget.owner, widget.name, latest.id, merged);
      }
      if (!mounted || !valid) return;
      ref.read(starListsRevision.notifier).state++;
      if (ModalRoute.isCurrentOf(context) == true) {
        Navigator.pop(context);
      }
    } catch (_) {
      if (valid) {
        setState(() => uncertain = true);
      }
    } finally {
      if (valid) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    if (!current(ref.watch(authProvider)) || account.activeLogin == null) {
      return MoeSelectionSheet(
        title: zh ? '账号已切换' : 'Account changed',
        onSave: null,
        sections: (_) => [Text(s.close)],
      );
    }
    return MoeSelectionSheet(
      title: zh ? '管理星标列表' : 'Manage lists',
      onSave: loading || failed || busy || uncertain ? null : save,
      sections: (term) {
        if (loading) return [const SkeletonRows(count: 3, subtitle: false)];
        if (failed || uncertain) {
          return [
            YumehubGroupedSection(
              children: [
                YumehubListRow(
                  title: uncertain
                      ? (zh ? '未确认保存结果，重新读取列表' : 'Unconfirmed. Reload lists')
                      : s.retry,
                  showChevron: false,
                  onTap: load,
                ),
              ],
            ),
          ];
        }
        final matches = groups
            .where(
              (e) =>
                  e.name.toLowerCase().contains(term) ||
                  e.description.toLowerCase().contains(term),
            )
            .toList();
        return [
          if (busy) Center(child: Text(s.loading)),
          if (!busy && term.isEmpty)
            YumehubGroupedSection(
              children: [
                YumehubListRow(
                  title: zh ? '新建列表' : 'New list',
                  showChevron: false,
                  leading: const Icon(LucideIcons.circlePlus, size: 20),
                  onTap: () async {
                    final created = await showMoePanel<StarList>(
                      context: context,
                      enableDrag: false,
                      builder: (_) =>
                          _NewList(account.activeLogin!, account.session),
                    );
                    if (valid && created != null) {
                      setState(() {
                        groups = [
                          created,
                          ...groups.where((g) => g.id != created.id),
                        ];
                        selected.add(created.id);
                      });
                    }
                  },
                ),
              ],
            ),
          if (matches.isNotEmpty)
            MoeLazyChoices(
              title: zh ? '列表' : 'Lists',
              count: matches.length,
              builder: (i) {
                final item = matches[i];
                return Semantics(
                  selected: selected.contains(item.id),
                  child: YumehubListRow(
                    title: item.name,
                    subtitle: item.description.isEmpty
                        ? null
                        : item.description,
                    showChevron: false,
                    trailing: selected.contains(item.id)
                        ? const Icon(LucideIcons.check, size: 20)
                        : null,
                    onTap: busy
                        ? null
                        : () => setState(() {
                            if (!selected.remove(item.id)) {
                              selected.add(item.id);
                            }
                          }),
                  ),
                );
              },
            ),
        ];
      },
    );
  }
}
