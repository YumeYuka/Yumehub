import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/data/api/work_creation.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';

class WorkChoiceSheet extends StatefulWidget {
  const WorkChoiceSheet({
    super.key,
    required this.title,
    required this.initial,
    required this.zh,
    this.options = const {},
    this.fetch,
    this.multiple = false,
  });
  final String title;
  final bool zh, multiple;
  final WorkChoices initial, options;
  final Future<AssigneePage> Function(String, String?)? fetch;
  @override
  State<WorkChoiceSheet> createState() => _WorkChoiceSheetState();
}

class _WorkChoiceSheetState extends State<WorkChoiceSheet> {
  late final selected = {...widget.initial};
  final loaded = <String, String>{};
  bool searching = false, loading = false, failed = false;
  String query = '';
  String? next;
  int generation = 0;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    if (widget.fetch != null) _fetch();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void _search(String value) {
    timer?.cancel();
    generation++;
    query = value.trim().toLowerCase();
    if (widget.fetch == null) return;
    loaded.clear();
    next = null;
    failed = false;
    loading = true;
    timer = Timer(const Duration(milliseconds: 250), _fetch);
  }

  Future<void> _fetch() async {
    final id = ++generation;
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final result = await widget.fetch!(query, next);
      if (id != generation || !mounted) return;
      loaded.addAll(result.users);
      next = result.next;
    } catch (_) {
      if (id == generation) failed = true;
    } finally {
      if (mounted && id == generation) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final choices = {...widget.options, ...loaded, ...selected}.entries
        .where(
          (e) =>
              loaded.containsKey(e.key) ||
              e.value.toLowerCase().contains(query),
        )
        .toList();
    return Column(
      children: [
        MoeSheetHeader(
          widget.title,
          showSave: widget.multiple,
          onSave: () => Navigator.pop(context, selected),
          onSearch: () => setState(() {
            searching = !searching;
            if (!searching) _search('');
          }),
        ),
        if (searching)
          Padding(
            padding: const EdgeInsets.all(12),
            child: CupertinoSearchTextField(
              autofocus: true,
              placeholder: widget.zh ? '搜索' : 'Search',
              onChanged: (v) => setState(() => _search(v)),
            ),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: choices.length + 1,
            itemBuilder: (context, index) {
              if (index == choices.length) {
                if (loading) {
                  return choices.isEmpty
                      ? const SkeletonRows(subtitle: false)
                      : const SkeletonRow(subtitle: false);
                }
                if (failed || next != null) {
                  return TextButton(
                    onPressed: _fetch,
                    child: Text(
                      failed
                          ? (widget.zh ? '重试' : 'Retry')
                          : (widget.zh ? '加载更多' : 'Load more'),
                    ),
                  );
                }
                return choices.isEmpty
                    ? Center(child: Text(widget.zh ? '无匹配' : 'No matches'))
                    : const SizedBox.shrink();
              }
              final entry = choices[index],
                  checked = selected.containsKey(choices[index].key);
              return YumehubListRow(
                title: entry.value,
                showChevron: false,
                trailing: checked
                    ? const Icon(LucideIcons.check, size: 20)
                    : null,
                onTap: () {
                  if (!widget.multiple) {
                    Navigator.pop(context, <String, String>{
                      if (entry.key.isNotEmpty) entry.key: entry.value,
                    });
                    return;
                  }
                  setState(() {
                    if (checked) {
                      selected.remove(entry.key);
                    } else {
                      selected[entry.key] = entry.value;
                    }
                  });
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
