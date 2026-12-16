import 'package:yumehub/ui/widgets/moe_menu.dart';
import 'package:yumehub/ui/widgets/moe_switch.dart';
import 'dart:convert';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/api/profile.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';

final _aliases = rootBundle
    .loadString('assets/status_emoji_aliases.json')
    .then((v) => jsonDecode(v) as Map);
final _categories = rootBundle
    .loadString('assets/status_emojis.json')
    .then((v) => jsonDecode(v) as List);

class StatusEmoji extends StatelessWidget {
  const StatusEmoji(this.value, {super.key});
  final String value;
  @override
  Widget build(BuildContext context) => !value.startsWith(':')
      ? Text(value)
      : FutureBuilder(
          future: _aliases,
          builder: (_, s) => Text(s.data?[value.replaceAll(':', '')] ?? ''),
        );
}

class StatusSheet extends ConsumerStatefulWidget {
  const StatusSheet(this.status, {super.key});
  final Map<String, dynamic>? status;
  @override
  ConsumerState<StatusSheet> createState() => _StatusSheetState();
}

class _StatusSheetState extends ConsumerState<StatusSheet> {
  late final message = TextEditingController(text: widget.status?['message']);
  late String? emoji = widget.status?['emoji'];
  late bool limited = widget.status?['indicatesLimitedAvailability'] == true;
  late String org = widget.status?['organization']?['id'] ?? '';
  final organizations = <String, String>{};
  int? expiry;
  bool busy = false, failed = false;
  @override
  void initState() {
    super.initState();
    loadOrganizations();
  }

  Future<void> loadOrganizations() async {
    try {
      final result = await ref
          .read(githubClientProvider)
          .queryGraph(
            'query StatusOrganizations {viewer{organizations(first:100){nodes{id login}}}}',
          );
      if (!mounted) return;
      setState(() {
        for (final o in result['viewer']['organizations']['nodes']) {
          organizations[o['id']] = o['login'];
        }
      });
    } catch (_) {
      /* Public status does not require organization access. */
    }
  }

  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  Future<void> save({bool clear = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      failed = false;
    });
    final until = expiry == null
        ? DateTime.tryParse(widget.status?['expiresAt'] ?? '')
        : expiry == 0
        ? null
        : DateTime.now().add(Duration(minutes: expiry!));
    try {
      await ref
          .read(githubClientProvider)
          .changeStatus(
            message: clear ? null : message.text.trim(),
            emoji: clear ? null : emoji,
            busy: !clear && limited,
            organization: clear || org.isEmpty ? null : org,
            expires: clear ? null : until,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          failed = true;
        });
      }
    }
  }

  Future<void> pickEmoji(bool zh) async {
    final categories = await _categories;
    if (!mounted) return;
    final result = await showMoeSheet<String>(
      context,
      Builder(
        builder: (c) => CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: TextButton(
                onPressed: () => Navigator.pop(c, ''),
                child: Text(zh ? '不使用表情' : 'No emoji'),
              ),
            ),
            for (final (i, group) in categories.indexed) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    zh
                        ? [
                            '表情',
                            '人物',
                            '自然',
                            '饮食',
                            '旅行',
                            '活动',
                            '物品',
                            '符号',
                            '旗帜',
                          ][i]
                        : group['category'],
                  ),
                ),
              ),
              SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 49,
                ),
                itemCount: (group['emojis'] as List).length,
                itemBuilder: (_, j) {
                  final v = group['emojis'][j];
                  return InkWell(
                    onTap: () => Navigator.pop(c, v),
                    child: Center(
                      child: Text(v, style: const TextStyle(fontSize: 24)),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
      height: .82,
    );
    if (mounted && result != null) {
      setState(() => emoji = result.isEmpty ? null : result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    final options = {
      0: zh ? '从不' : 'Never',
      30: zh ? '30 分钟' : '30 minutes',
      60: zh ? '1 小时' : '1 hour',
      240: zh ? '4 小时' : '4 hours',
      1440: zh ? '1 天' : '1 day',
      10080: zh ? '1 周' : '1 week',
    };
    final accent = Theme.of(context).colorScheme.primary;
    final canSave =
        !busy && (message.text.trim().isNotEmpty || emoji != null || limited);
    Widget menu<T>(
      String title,
      T value,
      Map<T, String> choices,
      ValueChanged<T> update,
    ) => MoeMenuButton<T>(
      tooltip: title,
      onSelected: update,
      entries: [
        for (final e in choices.entries)
          MoeMenuEntry(value: e.key, title: e.value),
      ],
      child: YumehubListRow(
        title: title,
        showChevron: false,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(choices[value] ?? '', style: TextStyle(color: accent)),
            Icon(LucideIcons.chevronsUpDown, size: 16, color: accent),
          ],
        ),
      ),
    );
    const gap = SizedBox(height: 12);
    return Column(
      children: [
        MoeSheetHeader(
          zh ? '编辑状态' : 'Edit status',
          onSave: canSave ? save : null,
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              YumehubGroupedSection(
                footer: zh
                    ? '剩余 ${80 - message.text.characters.length} 个字符'
                    : '${80 - message.text.characters.length} remaining',
                children: [
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: zh ? '选择表情' : 'Emoji',
                          onPressed: () => pickEmoji(zh),
                          icon: emoji == null
                              ? const Icon(LucideIcons.smile)
                              : StatusEmoji(emoji!),
                        ),
                        Expanded(
                          child: TextField(
                            controller: message,
                            maxLength: 80,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              border: InputBorder.none,
                              counterText: '',
                              hintText: zh ? '在忙什么？' : "What's happening?",
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              gap,
              YumehubGroupedSection(
                footer: zh
                    ? '当其他人提及你、分配你或请求你评审时，GitHub 会让他们知道你的空闲时间有限。'
                    : 'Let others know you have limited availability.',
                children: [
                  YumehubListRow(
                    title: zh ? '忙碌' : 'Busy',
                    trailing: MoeSwitch(
                      value: limited,
                      activeTrackColor: accent,
                      onChanged: (v) => setState(() => limited = v),
                    ),
                  ),
                ],
              ),
              gap,
              YumehubGroupedSection(
                dividerIndent: 18,
                children: [
                  menu(
                    zh ? '在以下时间后清除' : 'Clear after',
                    expiry ?? 0,
                    options,
                    (v) => setState(() => expiry = v),
                  ),
                  menu(zh ? '可见性' : 'Visibility', org, {
                    '': zh ? '所有人' : 'Everyone',
                    if (org.isNotEmpty)
                      org: widget.status?['organization']?['login'] ?? '',
                    ...organizations,
                  }, (v) => setState(() => org = v)),
                ],
              ),
              gap,
              if (failed) Center(child: Text(s.loadFailed)),
              if (busy) const CupertinoActivityIndicator(),
              TextButton(
                onPressed: widget.status == null || busy
                    ? null
                    : () => save(clear: true),
                child: Text(zh ? '清除状态' : 'Clear status'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
