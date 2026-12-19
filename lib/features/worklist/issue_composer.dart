import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/api/work_creation.dart';
import 'package:yumehub/data/api/workspace.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/workspaces/branch_picker.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'work_choices.dart';

Future<WorkItem?> composeIssue(
  BuildContext context,
  String owner,
  String repo,
) => showMoeSheet<WorkItem>(
  context,
  _Composer(owner, repo),
  height: .82,
  enableDrag: false,
);
Future<WorkItem?> composePull(
  BuildContext context,
  String owner,
  String repo,
  String defaultBranch,
) => showMoeSheet<WorkItem>(
  context,
  _Composer(owner, repo, defaultBranch: defaultBranch),
  height: .82,
  enableDrag: false,
);

class _Composer extends ConsumerStatefulWidget {
  const _Composer(this.owner, this.repo, {this.defaultBranch});
  final String owner, repo;
  final String? defaultBranch;
  @override
  ConsumerState<_Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<_Composer>
    with WidgetsBindingObserver {
  final title = TextEditingController(), body = TextEditingController();
  final branches = <String, BranchResults>{};
  late final session = ref.read(authProvider).session;
  late final String keyName =
      'work-draft:${ref.read(authProvider).activeLogin}:$repository:${pull ? 'pr' : 'issue'}';
  String get repository => '${widget.owner}/${widget.repo}';
  bool get pull => widget.defaultBranch != null;
  late String base = widget.defaultBranch ?? '';
  String head = '';
  bool draft = false,
      preview = false,
      busy = false,
      failed = false,
      uncertain = false,
      ready = false,
      done = false,
      optionsFailed = false,
      saveFailed = false;
  String? template, type, milestone;
  WorkChoices labels = {}, users = {};
  IssueOptions? options;
  Map<String, dynamic>? beforeTemplate;
  SharedPreferences? prefs;
  Timer? timer;
  bool get active => mounted && session == ref.read(authProvider).session;
  bool get configured =>
      template != null ||
      type != null ||
      milestone != null ||
      labels.isNotEmpty ||
      users.isNotEmpty;
  bool get valid =>
      active &&
      ready &&
      !busy &&
      !uncertain &&
      title.text.trim().isNotEmpty &&
      (pull
          ? head.isNotEmpty && base.isNotEmpty && base != head
          : !configured || options != null);
  Map<String, dynamic> snapshot() => {
    'title': title.text,
    'body': body.text,
    'head': head,
    'base': base,
    'draft': draft,
    'template': template,
    'type': type,
    'milestone': milestone,
    'labels': labels,
    'users': users,
    'uncertain': uncertain,
  };
  void restore(Map<String, dynamic> raw) {
    title.text = raw['title'];
    body.text = raw['body'];
    head = raw['head'];
    base = raw['base'];
    draft = raw['draft'];
    template = raw['template'];
    type = raw['type'];
    milestone = raw['milestone'];
    labels = Map<String, String>.from(raw['labels']);
    users = Map<String, String>.from(raw['users']);
    uncertain = raw['uncertain'];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  Future<void> _init() async {
    final api = ref.read(githubClientProvider);
    // Bind the draft to the account that opened the sheet, not the next login.
    final key = keyName;
    if (!active) return;
    if (!pull && api.authenticated) _options();
    try {
      prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final raw = prefs!.getString(key);
      if (raw != null) {
        final value = jsonDecode(raw);
        restore(value);
        beforeTemplate = value['before'];
      }
    } catch (_) {
      saveFailed = true;
    }
    if (mounted) setState(() => ready = true);
  }

  Future<void> _options() async {
    if (optionsFailed) setState(() => optionsFailed = false);
    try {
      final data = await ref
          .read(githubClientProvider)
          .issueOptions(widget.owner, widget.repo);
      if (active) setState(() => options = data);
    } catch (_) {
      if (mounted) setState(() => optionsFailed = true);
    }
  }

  void _change(VoidCallback edit) {
    setState(edit);
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 400), _save);
  }

  Future<bool> _save() async {
    timer?.cancel();
    if (!ready || done) return true;
    try {
      final saved = await prefs?.setString(
        keyName,
        jsonEncode({...snapshot(), 'before': beforeTemplate}),
      );
      if (saved != true) throw StateError('draft');
      if (saveFailed && mounted) setState(() => saveFailed = false);
      return true;
    } catch (_) {
      if (mounted) setState(() => saveFailed = true);
      return false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _save();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (timer?.isActive == true) _save();
    timer?.cancel();
    title.dispose();
    body.dispose();
    super.dispose();
  }

  Future<void> chooseBranch(bool source, String label) async {
    final result = await showMoeSheet<String>(
      context,
      BranchPicker(
        owner: widget.owner,
        repo: widget.repo,
        selected: source ? head : base,
        cache: branches,
        title: label,
        allowFork: source,
      ),
    );
    if (active && result != null) {
      _change(() {
        if (source) {
          head = result;
        } else {
          base = result;
        }
      });
    }
  }

  Future<void> select(
    String label,
    WorkChoices choices,
    String? value,
    ValueChanged<String?> apply,
  ) async {
    final result = await showMoeSheet<WorkChoices>(
      context,
      WorkChoiceSheet(
        title: label,
        initial: {?value: choices[value] ?? value},
        options: choices,
        zh: ref.read(appPreferencesProvider).strings.isZh,
      ),
    );
    if (active && result != null) _change(() => apply(result.keys.firstOrNull));
  }

  Future<void> chooseMany(String label, bool people) async {
    final api = ref.read(githubClientProvider);
    final result = await showMoeSheet<WorkChoices>(
      context,
      WorkChoiceSheet(
        title: label,
        multiple: true,
        zh: ref.read(appPreferencesProvider).strings.isZh,
        initial: people ? users : labels,
        options: people ? const {} : options!.labels,
        fetch: people
            ? (q, cursor) =>
                  api.assignable(widget.owner, widget.repo, q, cursor)
            : null,
      ),
    );
    if (active && result != null) {
      _change(() {
        if (people) {
          users = result;
        } else {
          labels = result;
        }
      });
    }
  }

  void changeTemplate(String? choice) {
    if (choice == template) return;
    if (choice == null) {
      if (beforeTemplate != null) restore(beforeTemplate!);
      beforeTemplate = null;
      template = null;
      return;
    }
    beforeTemplate ??= snapshot();
    final t = options!.templates[choice]!;
    template = choice;
    title.text = t.title;
    body.text = t.body;
    labels = t.labels;
    users = t.users;
    type = t.type;
  }

  Future<void> send() async {
    if (!valid || done) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      failed = false;
      uncertain = true;
    });
    if (!await _save() || !active) {
      if (mounted) {
        setState(() {
          busy = false;
          uncertain = false;
        });
      }
      return;
    }
    try {
      final api = ref.read(githubClientProvider);
      final name = title.text.trim();
      final item = pull
          ? await api.createPull(
              widget.owner,
              widget.repo,
              title: name,
              body: body.text,
              head: head,
              base: base,
              draft: draft,
            )
          : configured
          ? await api.createConfiguredIssue(
              repository: repository,
              repositoryId: options!.id,
              title: name,
              body: body.text,
              labels: labels.keys.toList(),
              assignees: users.keys.toList(),
              type: type,
              milestone: milestone,
              template: template,
            )
          : await api.createIssue(widget.owner, widget.repo, name, body.text);
      if (item.number <= 0) throw const FormatException('Unconfirmed');
      done = true;
      try {
        await prefs?.remove(keyName);
      } catch (_) {
        /* A local cleanup failure cannot invalidate a confirmed submission. */
      }
      if (mounted) Navigator.pop(context, active ? item : null);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        busy = false;
        failed = true;
        uncertain =
            error is FormatException ||
            error is DioException &&
                (error.response == null ||
                    (error.response?.statusCode ?? 500) >= 500);
      });
      await _save();
    }
  }

  Future<void> _acknowledge(bool zh) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          zh
              ? '已检查远端，确认没有创建？'
              : 'Checked GitHub and confirmed nothing was created?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(zh ? '取消' : 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(zh ? '确认' : 'Confirm'),
          ),
        ],
      ),
    );
    if (mounted && ok == true) {
      _change(() {
        failed = false;
        uncertain = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    ref.watch(authProvider.select((a) => a.session));
    final data = options;
    final labelTitle = zh ? '标签' : 'Labels',
        assigneeTitle = zh ? '负责人' : 'Assignees',
        headTitle = zh ? '源分支' : 'Head branch',
        baseTitle = zh ? '目标分支' : 'Base branch';
    Widget choice(
      String name,
      WorkChoices choices,
      String none,
      String? selected,
      ValueChanged<String?> apply,
    ) => YumehubListRow(
      title: name,
      trailingText: choices[selected] ?? none,
      onTap: () => select(name, {'': none, ...choices}, selected, apply),
    );
    return PopScope(
      canPop: !busy,
      child: Column(
        children: [
          IgnorePointer(
            ignoring: busy,
            child: MoeSheetHeader(
              pull
                  ? (zh ? '新建拉取请求' : 'New pull request')
                  : (zh ? '新建议题' : s.newIssue),
              onSave: valid ? send : null,
            ),
          ),
          if (uncertain && !busy && active)
            TextButton(
              onPressed: () => _acknowledge(zh),
              child: Text(
                zh
                    ? '创建结果不确定，请先核对 GitHub，点此确认'
                    : 'Submission uncertain. Check GitHub, then tap to confirm.',
              ),
            ),
          if (saveFailed || !active)
            Text(
              !active
                  ? (zh ? '账号已切换' : 'Account changed')
                  : (zh ? '草稿保存失败' : 'Unable to save draft'),
            ),
          Expanded(
            child: !ready
                ? const SkeletonPage(child: MarkdownSkeleton())
                : AbsorbPointer(
                    absorbing: busy || uncertain || !active,
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Text('${widget.owner} / ${widget.repo}'),
                        const SizedBox(height: 12),
                        if (data != null && data.templates.isNotEmpty)
                          choice(
                            zh ? '议题模板' : 'Issue template',
                            {for (final k in data.templates.keys) k: k},
                            zh ? '不使用模板' : 'No template',
                            template,
                            changeTemplate,
                          ),
                        TextField(
                          controller: title,
                          enabled: !busy && !uncertain,
                          onChanged: (_) => _change(() {}),
                          decoration: InputDecoration(
                            hintText: zh ? '标题' : 'Title',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        if (pull) ...[
                          const SizedBox(height: 12),
                          YumehubGroupedSection(
                            margin: EdgeInsets.zero,
                            children: [
                              YumehubListRow(
                                leading: const Icon(
                                  LucideIcons.gitBranch,
                                  size: 20,
                                ),
                                title: headTitle,
                                trailingText: head,
                                onTap: () => chooseBranch(true, headTitle),
                              ),
                              YumehubListRow(
                                leading: const Icon(
                                  LucideIcons.cornerDownRight,
                                  size: 20,
                                ),
                                title: baseTitle,
                                trailingText: base,
                                onTap: () => chooseBranch(false, baseTitle),
                              ),
                              SwitchListTile.adaptive(
                                title: Text(s.draft),
                                value: draft,
                                onChanged: (v) => _change(() => draft = v),
                              ),
                            ],
                          ),
                          if (head.isNotEmpty && head == base)
                            Text(
                              zh ? '源分支与目标分支不能相同' : 'Choose different branches',
                            ),
                        ],
                        if (optionsFailed)
                          TextButton(
                            onPressed: _options,
                            child: Text(
                              zh ? '重新加载议题选项' : 'Retry issue options',
                            ),
                          ),
                        if (data != null) ...[
                          const SizedBox(height: 12),
                          YumehubGroupedSection(
                            margin: EdgeInsets.zero,
                            children: [
                              if (data.types.isNotEmpty)
                                choice(
                                  zh ? '议题类型' : 'Issue type',
                                  data.types,
                                  zh ? '无类型' : 'No type',
                                  type,
                                  (v) => type = v,
                                ),
                              if (data.milestones.isNotEmpty)
                                choice(
                                  zh ? '里程碑' : 'Milestone',
                                  data.milestones,
                                  zh ? '无里程碑' : 'No milestone',
                                  milestone,
                                  (v) => milestone = v,
                                ),
                              if (data.labels.isNotEmpty)
                                YumehubListRow(
                                  title: labelTitle,
                                  subtitle: labels.isEmpty
                                      ? (zh ? '无标签' : 'No labels')
                                      : labels.values.join(', '),
                                  onTap: () => chooseMany(labelTitle, false),
                                ),
                              YumehubListRow(
                                title: assigneeTitle,
                                subtitle: users.isEmpty
                                    ? (zh ? '未分配' : 'Unassigned')
                                    : users.values.join(', '),
                                onTap: () => chooseMany(assigneeTitle, true),
                              ),
                            ],
                          ),
                        ],
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () => setState(() => preview = !preview),
                            child: Text(
                              preview
                                  ? s.edit
                                  : zh
                                  ? '预览'
                                  : 'Preview',
                            ),
                          ),
                        ),
                        if (preview)
                          YumehubMarkdownView(data: body.text)
                        else
                          TextField(
                            enabled: !busy && !uncertain,
                            controller: body,
                            minLines: 5,
                            maxLines: 18,
                            onChanged: (_) => _change(() {}),
                            decoration: InputDecoration(
                              hintText: zh
                                  ? '描述（支持 Markdown）'
                                  : 'Description (Markdown)',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        if (failed && !uncertain)
                          Text(
                            zh
                                ? '提交失败，草稿已保留'
                                : 'Submission failed. Draft retained.',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: valid ? send : null,
                          child: Text(busy ? s.loading : s.submit),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
