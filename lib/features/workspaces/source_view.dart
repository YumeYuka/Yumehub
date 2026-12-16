import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';

class SourceView extends StatefulWidget {
  const SourceView({
    super.key,
    required this.content,
    required this.zh,
    this.initialMatch,
    required this.lineUrl,
    this.permalink,
    this.blame,
    this.initialLine,
  });
  final String content;
  final String? initialMatch;
  final bool zh;
  final Uri lineUrl;
  final Uri? permalink;
  final ValueChanged<int>? blame;
  final int? initialLine;
  @override
  State<SourceView> createState() => _SourceViewState();
}

class _SourceViewState extends State<SourceView> {
  final vertical = ScrollController(), horizontal = ScrollController();
  late final lines = widget.content.replaceAll('\r\n', '\n').split('\n');
  late final search = TextEditingController(text: widget.initialMatch);
  final pointers = <int, Offset>{};
  late final longest = lines.fold<int>(
    0,
    (n, line) => math.max(n, line.length),
  );
  int? selected, rangeStart, rangeEnd;
  int current = 0;
  List<int> hits = [];
  double font = 13, initialDistance = 0, initialFont = 13;
  double get extent => font * 1.65;
  bool searching = false;
  @override
  void initState() {
    super.initState();
    if (search.text.isNotEmpty) {
      searching = true;
      _find(search.text);
    } else if (widget.initialLine != null) {
      _reveal((widget.initialLine! - 1).clamp(0, lines.length - 1));
    }
  }

  @override
  void dispose() {
    vertical.dispose();
    horizontal.dispose();
    search.dispose();
    super.dispose();
  }

  void _reveal(int row) {
    rangeStart = rangeEnd = null;
    selected = row;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !vertical.hasClients) return;
      final offset = (row * extent - vertical.position.viewportDimension * .35)
          .clamp(0.0, vertical.position.maxScrollExtent);
      vertical.jumpTo(offset);
      if (horizontal.hasClients) {
        final i = searching
            ? lines[row].toLowerCase().indexOf(search.text.toLowerCase())
            : 0;
        horizontal.jumpTo(
          ((i - 5) * font * .61).clamp(
            0.0,
            horizontal.position.maxScrollExtent,
          ),
        );
      }
    });
  }

  void _find(String text) {
    final needle = text.toLowerCase();
    current = 0;
    hits = needle.isEmpty
        ? []
        : [
            for (final (i, line) in lines.indexed)
              if (line.toLowerCase().contains(needle)) i,
          ];
    if (hits.isEmpty) {
      selected = null;
    } else {
      _reveal(hits.first);
    }
  }

  void _step(int delta) {
    setState(() {
      current = (current + delta) % hits.length;
      _reveal(hits[current]);
    });
  }

  Future<void> _jump() async {
    final zh = widget.zh;
    int? line;
    final result = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(zh ? '跳转到行' : 'Go to line'),
          content: TextField(
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(hintText: '1 – ${lines.length}'),
            onChanged: (v) => update(() {
              final n = int.tryParse(v);
              line = n != null && n >= 1 && n <= lines.length ? n : null;
            }),
            onSubmitted: (_) {
              if (line != null) Navigator.pop(context, line);
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(zh ? '取消' : 'Cancel'),
            ),
            TextButton(
              onPressed: line == null
                  ? null
                  : () => Navigator.pop(context, line),
              child: Text(zh ? '跳转' : 'Go'),
            ),
          ],
        ),
      ),
    );
    if (mounted && result != null) {
      setState(() {
        searching = false;
        _reveal(result - 1);
      });
    }
  }

  Future<void> _actions(int i) async {
    final start = math.min(rangeStart ?? i, i),
        end = math.max(rangeStart ?? i, i);
    final fragment = start == end
        ? 'L${start + 1}'
        : 'L${start + 1}-L${end + 1}';
    setState(() {
      selected = i;
      rangeStart = start;
      rangeEnd = end;
    });
    final zh = widget.zh;
    final action = await showMoePanel<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  '$fragment   ${lines[start]}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                ),
              ),
              ListTile(
                leading: const Icon(LucideIcons.textSelect),
                title: Text(zh ? '选择结束行' : 'Select end line'),
                onTap: () => Navigator.pop(c, 'range'),
              ),
              ListTile(
                leading: const Icon(LucideIcons.copy),
                title: Text(
                  zh ? (start == end ? '复制此行' : '复制所选行') : 'Copy lines',
                ),
                onTap: () => Navigator.pop(c, 'copy'),
              ),
              ListTile(
                leading: const Icon(LucideIcons.link),
                title: Text(zh ? '复制行链接' : 'Copy link to lines'),
                onTap: () => Navigator.pop(c, 'link'),
              ),
              if (widget.permalink != null)
                ListTile(
                  leading: const Icon(LucideIcons.link2),
                  title: Text(zh ? '复制永久链接' : 'Copy permalink'),
                  onTap: () => Navigator.pop(c, 'permalink'),
                ),
              if (widget.blame != null)
                ListTile(
                  leading: const Icon(LucideIcons.gitCommitHorizontal),
                  title: Text(zh ? '追溯第 ${i + 1} 行' : 'Blame line ${i + 1}'),
                  onTap: () => Navigator.pop(c, 'blame'),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'range') {
      setState(() {
        rangeStart = i;
        rangeEnd = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            zh ? '点击另一个行号以选择区间' : 'Tap another line number to finish selection',
          ),
        ),
      );
      return;
    }
    setState(() {
      rangeStart = rangeEnd = null;
    });
    if (action == null) return;
    if (action == 'blame') {
      widget.blame!(i + 1);
      return;
    }
    final text = action == 'copy'
        ? lines.sublist(start, end + 1).join('\n')
        : (action == 'permalink' ? widget.permalink! : widget.lineUrl)
              .replace(fragment: fragment)
              .toString();
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(zh ? '已复制' : 'Copied')));
    }
  }

  double get distance =>
      (pointers.values.first - pointers.values.last).distance;
  void _zoom(PointerMoveEvent p) {
    pointers[p.pointer] = p.localPosition;
    if (pointers.length != 2 || initialDistance < 1 || !vertical.hasClients) {
      return;
    }
    final next = (initialFont * distance / initialDistance).clamp(9.0, 26.0);
    if ((font - next).abs() < .1) return;
    final y = (pointers.values.first.dy + pointers.values.last.dy) / 2;
    final offset = (vertical.offset + y) * next / font - y;
    setState(() => font = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && vertical.hasClients) {
        vertical.jumpTo(offset.clamp(0.0, vertical.position.maxScrollExtent));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final zh = widget.zh, accent = Theme.of(context).colorScheme.primary;
    final muted = YumehubColors.secondaryText(
      Theme.of(context).brightness == Brightness.dark,
    );
    final gutter = math.max(
      48.0,
      lines.length.toString().length * font * .65 + 22,
    );
    return Column(
      children: [
        Row(
          children: [
            const SizedBox(width: 15),
            if (searching) ...[
              Expanded(
                child: TextField(
                  controller: search,
                  autofocus: widget.initialMatch == null,
                  decoration: InputDecoration(
                    hintText: zh ? '在文件中查找' : 'Find in file',
                    border: InputBorder.none,
                  ),
                  onChanged: (text) => setState(() => _find(text)),
                  onSubmitted: (_) {
                    if (hits.isNotEmpty) _step(1);
                  },
                ),
              ),
              Text('${hits.isEmpty ? 0 : current + 1}/${hits.length}'),
              IconButton(
                onPressed: hits.isEmpty ? null : () => _step(-1),
                icon: const Icon(LucideIcons.chevronUp),
              ),
              IconButton(
                onPressed: hits.isEmpty ? null : () => _step(1),
                icon: const Icon(LucideIcons.chevronDown),
              ),
            ] else ...[
              Expanded(
                child: Text(
                  zh ? '${lines.length} 行' : '${lines.length} lines',
                  style: TextStyle(color: muted),
                ),
              ),
              IconButton(
                onPressed: _jump,
                tooltip: zh ? '跳转到行' : 'Go to line',
                icon: const Icon(LucideIcons.hash, size: 19),
              ),
            ],
            IconButton(
              onPressed: () => setState(() => searching = !searching),
              tooltip: searching ? (zh ? '关闭' : 'Close') : (zh ? '查找' : 'Find'),
              icon: Icon(
                searching ? LucideIcons.x : LucideIcons.search,
                size: 19,
              ),
            ),
          ],
        ),
        Expanded(
          child: Listener(
            onPointerDown: (p) {
              pointers[p.pointer] = p.localPosition;
              if (pointers.length == 2) {
                initialDistance = distance;
                initialFont = font;
              }
            },
            onPointerMove: _zoom,
            onPointerUp: (p) => pointers.remove(p.pointer),
            onPointerCancel: (p) => pointers.remove(p.pointer),
            child: LayoutBuilder(
              builder: (context, box) {
                final width = math.max(
                  box.maxWidth,
                  (gutter + longest * font + 48).clamp(0.0, 2000000.0),
                );
                return Scrollbar(
                  controller: vertical,
                  notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
                  child: SingleChildScrollView(
                    controller: horizontal,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: width,
                      child: SelectionArea(
                        child: ListView.builder(
                          controller: vertical,
                          itemCount: lines.length,
                          itemExtent: extent,
                          padding: const EdgeInsets.only(bottom: 60),
                          itemBuilder: (context, i) => ColoredBox(
                            color:
                                i == selected ||
                                    (rangeStart != null &&
                                        rangeEnd != null &&
                                        i >= rangeStart! &&
                                        i <= rangeEnd!)
                                ? accent.withValues(alpha: .17)
                                : Colors.transparent,
                            child: Row(
                              children: [
                                SelectionContainer.disabled(
                                  child: InkWell(
                                    onTap: () => _actions(i),
                                    child: SizedBox(
                                      width: gutter,
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          right: 12,
                                        ),
                                        child: Text(
                                          '${i + 1}',
                                          textScaler: TextScaler.noScaling,
                                          textAlign: TextAlign.end,
                                          style: TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: font,
                                            color: muted,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    lines[i],
                                    maxLines: 1,
                                    softWrap: false,
                                    textScaler: TextScaler.noScaling,
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: font,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
