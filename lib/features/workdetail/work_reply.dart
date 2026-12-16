import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';

class WorkReply extends ConsumerStatefulWidget {
  const WorkReply(this.item, {super.key, this.quote});
  final WorkItem item;
  final String? quote;
  @override
  ConsumerState<WorkReply> createState() => _WorkReplyState();
}

class _WorkReplyState extends ConsumerState<WorkReply>
    with WidgetsBindingObserver {
  final text = TextEditingController();
  late final int session;
  late final String key;
  SharedPreferences? prefs;
  Timer? timer;
  bool preview = false,
      busy = false,
      uncertain = false,
      failed = false,
      done = false,
      saveFailed = false;
  bool get active => mounted && session == ref.read(authProvider).session;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final auth = ref.read(authProvider);
    session = auth.session;
    key =
        'work-reply:${auth.activeLogin}:${widget.item.repoFullName}:${widget.item.number}';
    init();
  }

  Future<void> init() async {
    try {
      final store = await SharedPreferences.getInstance();
      if (!active) return;
      final raw = store.getString(key);
      if (raw != null) {
        final draft = jsonDecode(raw);
        text.text = draft['text'];
        uncertain = draft['pending'] == true;
      }
      if (widget.quote != null && !uncertain) {
        text.text = [
          if (text.text.isNotEmpty) text.text,
          widget.quote!.split('\n').map((line) => '> $line').join('\n'),
          '',
        ].join('\n\n');
      }
      setState(() => prefs = store);
    } catch (_) {
      if (mounted) setState(() => saveFailed = true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) save();
  }

  Future<bool> save() async {
    timer?.cancel();
    if (done || prefs == null) return false;
    try {
      final ok = await (text.text.isEmpty
          ? prefs!.remove(key)
          : prefs!.setString(
              key,
              jsonEncode({'text': text.text, 'pending': uncertain}),
            ));
      if (mounted && saveFailed == ok) setState(() => saveFailed = !ok);
      return ok;
    } catch (_) {
      if (mounted) setState(() => saveFailed = true);
      return false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    save();
    text.dispose();
    super.dispose();
  }

  Future<void> send() async {
    final body = text.text.trim();
    if (!active || busy || uncertain || body.isEmpty) return;
    setState(() {
      busy = true;
      uncertain = true;
      failed = false;
    });
    if (!await save() || !active) {
      if (mounted) {
        setState(() {
          busy = false;
          uncertain = false;
        });
      }
      return;
    }
    try {
      final parts = widget.item.repoFullName.split('/');
      final result = await ref
          .read(githubClientProvider)
          .createComment(parts.first, parts.last, widget.item.number, body);
      if (result.id <= 0) throw const FormatException();
      done = true;
      try {
        await prefs!.remove(key);
      } catch (_) {
        /* The persisted pending flag still prevents duplicates. */
      }
      if (mounted) Navigator.pop(context, active ? result : null);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        failed = true;
        uncertain =
            e is FormatException ||
            e is TimeoutException ||
            e is DioException &&
                (e.response == null || (e.response!.statusCode ?? 500) >= 500);
      });
      await save();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final zh = s.isZh;
    final enabled =
        ref.watch(authProvider).session == session && !busy && prefs != null;
    final canSend = enabled && !uncertain && text.text.trim().isNotEmpty;
    return PopScope(
      canPop: !busy,
      child: Column(
        children: [
          IgnorePointer(
            ignoring: busy,
            child: MoeSheetHeader(
              zh ? '添加评论' : 'Add a comment',
              onSave: canSend ? send : null,
            ),
          ),
          if (busy) const LinearProgressIndicator(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (saveFailed) Text(zh ? '无法保存草稿' : 'Could not save draft'),
                if (uncertain && !busy)
                  TextButton(
                    onPressed: !enabled
                        ? null
                        : () async {
                            final unlock = await showDialog<bool>(
                              context: context,
                              builder: (c) => AlertDialog(
                                title: Text(
                                  zh
                                      ? '已确认没有重复评论？'
                                      : 'Verified the comment was not posted?',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(c),
                                    child: Text(s.cancel),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.pop(c, true),
                                    child: Text(s.confirm),
                                  ),
                                ],
                              ),
                            );
                            if (active && unlock == true) {
                              setState(() {
                                uncertain = false;
                                failed = false;
                              });
                              save();
                            }
                          },
                    child: Text(
                      zh
                          ? '发送结果不确定，请先核对时间线再解锁'
                          : 'Check the timeline before retrying',
                    ),
                  )
                else if (failed)
                  Text(
                    zh ? '评论发送失败，草稿已保留' : 'Comment not sent. Draft retained.',
                  ),
                if (preview)
                  YumehubMarkdownView(data: text.text)
                else
                  TextField(
                    controller: text,
                    enabled: enabled && !uncertain,
                    minLines: 4,
                    maxLines: null,
                    decoration: InputDecoration(hintText: s.addComment),
                    onChanged: (_) {
                      setState(() {});
                      timer?.cancel();
                      timer = Timer(const Duration(milliseconds: 350), save);
                    },
                  ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    TextButton(
                      onPressed: enabled
                          ? () => setState(() => preview = !preview)
                          : null,
                      child: Text(
                        preview
                            ? s.edit
                            : zh
                            ? '预览'
                            : 'Preview',
                      ),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: canSend ? send : null,
                      child: Text(zh ? '发送' : 'Send'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
