import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/api/github_client.dart';
import 'package:yumehub/data/api/workspace.dart';
import 'package:yumehub/data/api/workspace_edit.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'branch_picker.dart';
import 'file_links.dart';

class EditFilePage extends ConsumerStatefulWidget {
  const EditFilePage({
    super.key,
    required this.target,
    required this.source,
    required this.login,
    required this.session,
  });
  final EditTarget target;
  final String source, login;
  final int session;
  @override
  ConsumerState<EditFilePage> createState() => _EditFilePageState();
}

class _EditFilePageState extends ConsumerState<EditFilePage>
    with WidgetsBindingObserver {
  late final editor = TextEditingController(text: widget.source);
  final undo = UndoHistoryController();
  final find = TextEditingController(), replacement = TextEditingController();
  final focus = FocusNode();
  late final keyName = widget.target.draftKey(widget.login);
  late final target = widget.target;
  SharedPreferences? prefs;
  bool ready = false,
      preview = false,
      search = false,
      closed = false,
      saveFailed = false,
      stale = false;
  Timer? debounce;
  late String original = target.originalBlob, previous = widget.source;
  bool get dirty => editor.text != widget.source;
  bool get active =>
      mounted &&
      ref.read(authProvider).session == widget.session &&
      ref.read(authProvider).activeLogin == widget.login;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restore();
  }

  Future<void> _restore() async {
    try {
      prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final raw = prefs!.getString(keyName);
      if (raw != null) {
        final draft = jsonDecode(raw);
        original = draft['blob'] as String;
        editor.text = previous = draft['text'] as String;
        stale = original != target.originalBlob && dirty;
        if (!dirty) original = target.originalBlob;
      }
    } catch (_) {
      saveFailed = true;
    }
    if (mounted) {
      editor.addListener(_changed);
      setState(() => ready = true);
    }
  }

  void _changed() {
    if (editor.text == previous || closed) return;
    previous = editor.text;
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 500), _save);
    setState(() {});
  }

  Future<bool> _save() async {
    if (!ready || closed) return true;
    debounce?.cancel();
    bool success = false;
    try {
      final storage = prefs ??= await SharedPreferences.getInstance();
      success = dirty
          ? await storage.setString(
              keyName,
              jsonEncode({'blob': original, 'text': editor.text}),
            )
          : await storage.remove(keyName);
    } catch (_) {
      success = false;
    }
    if (mounted && saveFailed != !success) {
      setState(() => saveFailed = !success);
    }
    return success;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _save();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    debounce?.cancel();
    editor.dispose();
    find.dispose();
    replacement.dispose();
    undo.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (closed) return;
    if (await _save() && mounted && !closed) {
      closed = true;
      Navigator.pop(context);
    }
  }

  Future<void> _discard(bool zh) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(zh ? '丢弃本地修改？' : 'Discard local edits?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(zh ? '取消' : 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(zh ? '丢弃' : 'Discard'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    debounce?.cancel();
    try {
      await prefs?.remove(keyName);
    } catch (_) {
      if (mounted) setState(() => saveFailed = true);
      return;
    }
    if (mounted) {
      closed = true;
      Navigator.pop(context);
    }
  }

  void _next({bool backwards = false}) {
    final query = find.text, text = editor.text;
    if (query.isEmpty) return;
    final selection = editor.selection;
    int index = backwards
        ? (selection.start > 0
              ? text.lastIndexOf(query, selection.start - 1)
              : -1)
        : text.indexOf(query, selection.end.clamp(0, text.length));
    if (index < 0) {
      index = backwards ? text.lastIndexOf(query) : text.indexOf(query);
    }
    if (index < 0) return;
    editor.selection = TextSelection(
      baseOffset: index,
      extentOffset: index + query.length,
    );
    focus.requestFocus();
  }

  void _replace(bool all) {
    final query = find.text,
        value = replacement.text,
        selection = editor.selection;
    if (query.isEmpty) return;
    if (all) {
      editor.text = editor.text.replaceAll(query, value);
      return;
    }
    if (!selection.isValid || selection.textInside(editor.text) != query) {
      _next();
      return;
    }
    editor.value = editor.value.replaced(
      TextRange(start: selection.start, end: selection.end),
      value,
    );
    _next();
  }

  Future<void> _submit() async {
    if (!dirty || !active || stale) return;
    if (!await _save() || !mounted || !active) return;
    final result = await showMoeSheet<String>(
      context,
      _CommitSheet(target: target, text: editor.text, active: () => active),
      height: .64,
      enableDrag: false,
    );
    if (result == null || !mounted) return;
    closed = true;
    debounce?.cancel();
    try {
      await prefs?.remove(keyName);
    } catch (_) {
      /* Never repeat a confirmed commit for a local cleanup error. */
    }
    if (mounted) Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    ref.watch(authProvider.select((a) => a.session));
    final path = target.path;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: MoeBar(
          title: path.split('/').last,
          onBack: _leave,
          actions: [
            if (isMarkdownPath(path))
              MoeAction(
                preview ? LucideIcons.code : LucideIcons.eye,
                zh ? '切换预览' : 'Toggle preview',
                () => setState(() {
                  preview = !preview;
                  search = false;
                }),
              ),
            MoeAction(
              LucideIcons.check,
              zh ? '提交更改' : 'Commit changes',
              dirty && !stale && ready && active ? _submit : null,
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: !ready
              ? const SkeletonPage(child: SourceSkeleton())
              : Column(
                  children: [
                    if (saveFailed || stale || !active)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          stale
                              ? (zh
                                    ? '远端文件已更改。请先复制草稿并对照最新版本，无法直接提交。'
                                    : 'Remote file changed. Copy your draft and compare it to the latest version before submitting.')
                              : saveFailed
                              ? (zh
                                    ? '本地草稿保存失败，请复制修改。'
                                    : 'Cannot save draft. Copy your edits.')
                              : (zh ? '账号已切换' : 'Account changed'),
                        ),
                      ),
                    if (!preview)
                      Row(
                        children: [
                          ValueListenableBuilder(
                            valueListenable: undo,
                            builder: (_, value, _) => Row(
                              children: [
                                MoeAction(
                                  LucideIcons.undo2,
                                  zh ? '撤销' : 'Undo',
                                  value.canUndo ? undo.undo : null,
                                ),
                                MoeAction(
                                  LucideIcons.redo2,
                                  zh ? '重做' : 'Redo',
                                  value.canRedo ? undo.redo : null,
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Text(
                              target.branch,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                            ),
                          ),
                          MoeAction(
                            LucideIcons.search,
                            s.search,
                            () => setState(() => search = !search),
                          ),
                          MoeAction(
                            LucideIcons.trash2,
                            zh ? '丢弃草稿' : 'Discard draft',
                            dirty || saveFailed ? () => _discard(zh) : null,
                          ),
                        ],
                      ),
                    if (search) ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: find,
                              autofocus: true,
                              decoration: InputDecoration(hintText: s.search),
                              onSubmitted: (_) => _next(),
                            ),
                          ),
                          MoeAction(
                            LucideIcons.chevronUp,
                            zh ? '上一处' : 'Previous',
                            () => _next(backwards: true),
                          ),
                          MoeAction(
                            LucideIcons.chevronDown,
                            zh ? '下一处' : 'Next',
                            _next,
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: replacement,
                              decoration: InputDecoration(
                                hintText: zh ? '替换为' : 'Replace with',
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => _replace(false),
                            child: Text(zh ? '替换' : 'Replace'),
                          ),
                          TextButton(
                            onPressed: () => _replace(true),
                            child: Text(zh ? '全部替换' : 'Replace all'),
                          ),
                        ],
                      ),
                    ],
                    Expanded(
                      child: IndexedStack(
                        index: preview ? 1 : 0,
                        children: [
                          TextField(
                            key: const ValueKey('source-editor'),
                            controller: editor,
                            focusNode: focus,
                            undoController: undo,
                            expands: true,
                            minLines: null,
                            maxLines: null,
                            textAlignVertical: TextAlignVertical.top,
                            autocorrect: false,
                            enableSuggestions: false,
                            smartQuotesType: SmartQuotesType.disabled,
                            smartDashesType: SmartDashesType.disabled,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 14,
                              height: 1.45,
                            ),
                            decoration: const InputDecoration(
                              contentPadding: EdgeInsets.all(12),
                              border: InputBorder.none,
                            ),
                          ),
                          if (preview)
                            SingleChildScrollView(
                              padding: const EdgeInsets.all(16),
                              child: YumehubMarkdownView(
                                data: editor.text,
                                baseUri: blobUri(
                                  target.owner,
                                  target.repo,
                                  target.branch,
                                  path,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _CommitSheet extends ConsumerStatefulWidget {
  const _CommitSheet({
    required this.target,
    required this.text,
    required this.active,
  });
  final EditTarget target;
  final String text;
  final bool Function() active;
  @override
  ConsumerState<_CommitSheet> createState() => _CommitSheetState();
}

class _CommitSheetState extends ConsumerState<_CommitSheet> {
  late String branch = widget.target.branch;
  final cache = <String, BranchResults>{};
  late String title = 'Update ${widget.target.path.split('/').last}';
  String body = '';
  String? error;
  bool busy = false;
  Future<void> _branch() async {
    final target = widget.target;
    final choice = await showMoeSheet<String>(
      context,
      BranchPicker(
        owner: target.owner,
        repo: target.repo,
        selected: branch,
        cache: cache,
      ),
    );
    if (mounted && choice != null) {
      setState(() {
        branch = choice;
        error = null;
      });
    }
  }

  Future<void> _confirm(bool zh) async {
    if (busy || title.trim().isEmpty || !widget.active()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(githubClientProvider)
          .commitEdit(
            widget.target,
            branch: branch,
            text: widget.text,
            title: title,
            body: body,
            active: () => mounted && widget.active(),
          );
      if (mounted) Navigator.pop(context, branch);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = switch (e) {
          WorkspaceConflict() =>
            zh
                ? '目标分支的文件已更改或不存在，未提交。'
                : 'File changed or missing on the target branch. Nothing submitted.',
          WorkspaceSessionChanged() =>
            zh ? '登录账号已更改，未提交。' : 'Account changed. Nothing submitted.',
          UnsupportedSource() =>
            zh ? '文件超过 4 MiB，未提交。' : 'File exceeds 4 MiB. Nothing submitted.',
          _ =>
            zh
                ? '未能确认提交，请先核对远端历史。草稿已保留。'
                : 'Commit unconfirmed. Check remote history before retrying. Draft retained.',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final zh = ref.watch(appPreferencesProvider).strings.isZh;
    return PopScope(
      canPop: !busy,
      child: AbsorbPointer(
        absorbing: busy,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            MoeSheetHeader(
              zh ? '提交更改' : 'Commit changes',
              onSave: busy || title.trim().isEmpty || !widget.active()
                  ? null
                  : () => _confirm(zh),
            ),
            ListTile(
              title: Text(zh ? '提交分支' : 'Commit branch'),
              subtitle: Text(branch),
              trailing: const Icon(LucideIcons.chevronRight),
              onTap: _branch,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  TextFormField(
                    initialValue: title,
                    decoration: InputDecoration(
                      labelText: zh ? '提交标题' : 'Summary',
                    ),
                    onChanged: (v) => setState(() => title = v),
                  ),
                  TextField(
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: zh ? '详细说明（可选）' : 'Description (optional)',
                    ),
                    onChanged: (v) => body = v,
                  ),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  if (busy) const LinearProgressIndicator(),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: busy || title.trim().isEmpty || !widget.active()
                        ? null
                        : () => _confirm(zh),
                    child: Text(zh ? '确认提交到 $branch' : 'Commit to $branch'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
