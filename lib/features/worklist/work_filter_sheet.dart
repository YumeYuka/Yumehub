import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/api/work_list.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';

class WorkFilterSheet extends ConsumerStatefulWidget {
  const WorkFilterSheet({
    super.key,
    required this.initial,
    required this.pull,
    this.options,
  });
  final WorkFilter initial;
  final bool pull;
  final Future<WorkOptions> Function()? options;
  @override
  ConsumerState<WorkFilterSheet> createState() => _WorkFilterSheetState();
}

class _WorkFilterSheetState extends ConsumerState<WorkFilterSheet> {
  late final draft = widget.initial.copy();
  bool searching = false, failed = false;
  String query = '';
  WorkOptions? options;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (widget.options == null) return;
    if (failed) setState(() => failed = false);
    try {
      final result = await widget.options!();
      if (mounted) setState(() => options = result);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    ref.listen(
      authProvider.select((a) => a.session),
      (_, _) => Navigator.maybePop(context),
    );
    final pull = widget.pull;
    final groups = <Widget>[];
    void group<T>(
      String title,
      Map<T, String> choices,
      T current,
      ValueChanged<T> apply, {
      bool Function(T)? checked,
    }) {
      final rows = [
        for (final entry in choices.entries)
          if (entry.value.toLowerCase().contains(query))
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 50),
              child: YumehubListRow(
                title: entry.value,
                showChevron: false,
                trailing: (checked?.call(entry.key) ?? (entry.key == current))
                    ? Icon(
                        LucideIcons.check,
                        size: 20,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
                onTap: () => setState(() => apply(entry.key)),
              ),
            ),
      ];
      if (rows.isNotEmpty) {
        groups.add(
          YumehubGroupedSection(
            header: title,
            dividerIndent: 16,
            children: rows,
          ),
        );
        groups.add(const SizedBox(height: 18));
      }
    }

    group(
      zh ? '状态' : 'State',
      {
        WorkState.all: s.all,
        WorkState.open: s.open,
        WorkState.closed: s.closed,
      },
      draft.state,
      (v) => draft.state = v,
    );
    group(
      zh ? '范围' : 'Scope',
      {
        WorkScope.all: s.all,
        WorkScope.author: zh ? '我创建的' : 'Created by me',
        WorkScope.assignee: zh ? '分配给我' : 'Assigned to me',
        WorkScope.mentions: zh ? '提及我' : 'Mentioning me',
        if (pull) WorkScope.review: zh ? '待我评审' : 'Review requested',
        if (widget.options != null)
          WorkScope.involves: zh ? '我参与的' : 'Involving me',
      },
      draft.scope,
      (v) {
        draft.scope = v;
        if (v == WorkScope.assignee) draft.unassigned = false;
      },
    );
    if (pull) {
      group(
        zh ? '评审状态' : 'Review status',
        {
          ReviewState.any: s.all,
          ReviewState.none: zh ? '暂无评审' : 'No reviews',
          ReviewState.required: zh ? '需要评审' : 'Review required',
          ReviewState.approved: zh ? '已批准' : 'Approved',
          ReviewState.changes: zh ? '请求修改' : 'Changes requested',
          ReviewState.reviewed: zh ? '我评审的' : 'Reviewed by me',
          ReviewState.notReviewed: zh ? '我尚未评审' : 'Not reviewed by me',
          ReviewState.team: zh ? '等待我或团队评审' : "Awaiting my or my team’s review",
          ReviewState.personal: zh ? '仅等待我评审' : 'Awaiting my review',
        },
        draft.review,
        (v) => draft.review = v,
      );
    }
    group(
      zh ? '筛选' : 'Filters',
      {
        if (pull) 'draft': zh ? '仅草稿' : 'Draft only',
        'noLabel': zh ? '无标签' : 'No labels',
        'noAssignee': zh ? '未分配' : 'Unassigned',
      },
      '',
      (v) {
        switch (v) {
          case 'draft':
            draft.draft = !draft.draft;
          case 'noLabel':
            draft.unlabeled = !draft.unlabeled;
            draft.label = null;
          case 'noAssignee':
            draft.unassigned = !draft.unassigned;
            if (draft.unassigned && draft.scope == WorkScope.assignee) {
              draft.scope = WorkScope.all;
            }
        }
      },
      checked: (v) => switch (v) {
        'draft' => draft.draft,
        'noLabel' => draft.unlabeled,
        _ => draft.unassigned,
      },
    );
    void names(
      String title,
      List<String>? values,
      String? current,
      ValueChanged<String?> apply,
    ) {
      if (values?.isNotEmpty == true || current != null) {
        group<String?>(
          title,
          {
            null: s.all,
            for (final v in {...?values, ?current}) v: v,
          },
          current,
          apply,
          checked: (v) =>
              current == v &&
              !(title == (zh ? '标签' : 'Labels') && draft.unlabeled),
        );
      }
    }

    names(zh ? '标签' : 'Labels', options?.labels, draft.label, (v) {
      draft.label = v;
      draft.unlabeled = false;
    });
    names(
      zh ? '里程碑' : 'Milestone',
      options?.milestones,
      draft.milestone,
      (v) => draft.milestone = v,
    );
    if (!pull) {
      names(
        zh ? '议题类型' : 'Issue type',
        options?.types,
        draft.issueType,
        (v) => draft.issueType = v,
      );
    }
    group(
      zh ? '排序' : 'Sort',
      {
        WorkSort.updated: zh ? '最近更新' : 'Recently updated',
        WorkSort.created: zh ? '最新创建' : 'Newest',
        WorkSort.comments: zh ? '评论最多' : 'Most comments',
      },
      draft.sort,
      (v) => draft.sort = v,
    );
    return Column(
      children: [
        MoeSheetHeader(
          zh ? '排序与筛选' : 'Sort and filter',
          onSave: () => Navigator.pop(context, draft),
          onSearch: () => setState(() {
            searching = !searching;
            query = '';
          }),
        ),
        if (searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: CupertinoSearchTextField(
              autofocus: true,
              placeholder: s.search,
              onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(2, 28, 2, 16),
            key: ValueKey(query),
            children: [
              ...groups,
              if (failed)
                TextButton(
                  onPressed: load,
                  child: Text(
                    zh ? '重试加载仓库筛选项' : 'Retry loading repository filters',
                  ),
                ),
              if (groups.isEmpty)
                Center(child: Text(zh ? '无匹配' : 'No matches')),
            ],
          ),
        ),
      ],
    );
  }
}
