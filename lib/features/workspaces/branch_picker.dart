import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/api/workspace.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';

class BranchPicker extends ConsumerStatefulWidget {
  const BranchPicker({
    super.key,
    required this.owner,
    required this.repo,
    required this.selected,
    required this.cache,
    this.title,
    this.allowFork = false,
  });
  final String owner, repo, selected;
  final String? title;
  final bool allowFork;
  final Map<String, BranchResults> cache;
  @override
  ConsumerState<BranchPicker> createState() => _BranchPickerState();
}

class _BranchPickerState extends ConsumerState<BranchPicker> {
  String query = '';
  bool searching = false, loading = false, failed = false;
  Timer? timer;
  int generation = 0;
  BranchResults? results;
  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void _search(String input) {
    generation++;
    timer?.cancel();
    query = input.trim();
    results = widget.cache[query];
    failed = false;
    loading = false;
    if (widget.allowFork && query.contains(':')) {
      final valid = RegExp(r'^[a-zA-Z0-9-]+:[^\s:]+$').hasMatch(query);
      results = (names: valid ? [query] : <String>[], next: null);
      return;
    }
    if (results != null) return;
    if (query.isEmpty) {
      _load();
    } else {
      timer = Timer(const Duration(milliseconds: 300), _load);
    }
  }

  Future<void> _load() async {
    if (loading) return;
    final id = ++generation;
    final session = ref.read(authProvider).session;
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final page = await ref
          .read(githubClientProvider)
          .branchPage(widget.owner, widget.repo, query, results?.next);
      if (!mounted ||
          id != generation ||
          ref.read(authProvider).session != session) {
        return;
      }
      final names = {
        if (query.isEmpty && widget.selected.isNotEmpty) widget.selected,
        ...?results?.names,
        ...page.names,
      }.toList();
      results = (names: names, next: page.next);
      widget.cache.remove(query);
      widget.cache[query] = results!;
      if (widget.cache.length > 8) widget.cache.remove(widget.cache.keys.first);
    } catch (_) {
      if (id == generation) failed = true;
    } finally {
      if (mounted && id == generation) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    ref.listen(
      authProvider.select((a) => a.session),
      (_, _) => Navigator.maybePop(context),
    );
    final names = results?.names ?? const <String>[];
    return Column(
      children: [
        MoeSheetHeader(
          widget.title ?? (zh ? '分支' : 'Branches'),
          onSave: null,
          showSave: false,
          onSearch: () => setState(() {
            searching = !searching;
            if (!searching) _search('');
          }),
        ),
        if (searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(
              autofocus: true,
              decoration: InputDecoration(
                hintText: widget.allowFork
                    ? (zh ? '搜索分支或输入 用户:分支' : 'Branch or owner:branch')
                    : (zh ? '搜索分支' : 'Search branches'),
                prefixIcon: const Icon(LucideIcons.search, size: 19),
              ),
              onChanged: (v) => setState(() => _search(v)),
            ),
          ),
        Flexible(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Material(
              color: YumehubColors.elevatedBackground(
                Theme.of(context).brightness == Brightness.dark,
              ),
              borderRadius: BorderRadius.circular(27),
              clipBehavior: Clip.antiAlias,
              child: NotificationListener<ScrollUpdateNotification>(
                onNotification: (n) {
                  if (n.metrics.extentAfter < 180 &&
                      results?.next != null &&
                      !loading &&
                      !failed) {
                    _load();
                  }
                  return false;
                },
                child: ListView.builder(
                  key: ValueKey(query),
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount:
                      names.length +
                      ((failed || results?.next != null || names.isEmpty)
                          ? 1
                          : 0),
                  itemBuilder: (context, index) {
                    if (index == names.length) {
                      if (!failed && results == null) {
                        return Column(
                          children: [
                            for (var i = 0; i < 4; i++)
                              const SkeletonRow(subtitle: false, size: 20),
                          ],
                        );
                      }
                      return SizedBox(
                        height: 56,
                        child: failed
                            ? TextButton(onPressed: _load, child: Text(s.retry))
                            : results == null || loading
                            ? const SkeletonRow(subtitle: false, size: 20)
                            : results?.next != null
                            ? TextButton(
                                onPressed: _load,
                                child: Text(zh ? '加载更多' : 'Load more'),
                              )
                            : Center(child: Text(s.noData)),
                      );
                    }
                    final name = names[index];
                    return InkWell(
                      onTap: () => Navigator.pop(context, name),
                      child: Container(
                        height: 50,
                        margin: const EdgeInsets.only(left: 16),
                        padding: const EdgeInsets.only(right: 16),
                        decoration: BoxDecoration(
                          border: index == 0
                              ? null
                              : Border(
                                  top: BorderSide(
                                    width: .4,
                                    color: Theme.of(context).dividerColor,
                                  ),
                                ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 16),
                              ),
                            ),
                            if (name == widget.selected)
                              const Icon(LucideIcons.check, size: 20),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
