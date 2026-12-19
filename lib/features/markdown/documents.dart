import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

import 'document_store.dart';
export 'document_store.dart';

class OfflineLibrary extends ConsumerStatefulWidget {
  const OfflineLibrary({super.key});
  @override
  ConsumerState<OfflineLibrary> createState() => _OfflineLibraryState();
}

class _OfflineLibraryState extends ConsumerState<OfflineLibrary> {
  late final store = DocumentStore(ref.read(authProvider).activeLogin ?? '');
  late var future = store.list();
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    return MoeRootPage(
      title: zh ? '离线文档' : 'Offline documents',
      subpage: true,
      slivers: [
        SliverToBoxAdapter(
          child: FutureBuilder(
            future: future,
            builder: (context, snap) {
              if (snap.hasError) {
                return ErrorRetryView(
                  message: s.loadFailed,
                  retryLabel: s.retry,
                  onRetry: () => setState(() => future = store.list()),
                );
              }
              if (!snap.hasData) return const SkeletonRows(size: 22);
              final rows = snap.data!;
              if (rows.isEmpty) {
                return EmptyStateView(
                  message: zh
                      ? '在 README 或 Markdown 文件中打开阅读器，点击下载图标即可离线保存。'
                      : 'Open a README or Markdown file in the reader and tap Download.',
                );
              }
              return YumehubGroupedSection(
                children: [
                  for (final row in rows)
                    YumehubListRow(
                      title: row.title,
                      subtitle:
                          '${row.modified.toLocal().toString().substring(0, 16)} · ${(row.size / 1024).toStringAsFixed(1)} KB${row.total == 0 ? '' : ' · ${row.count}/${row.total} ${zh ? '张图片' : 'images'}'}',
                      leading: const Icon(LucideIcons.fileText),
                      onTap: () async {
                        DocumentSnapshot snapshot;
                        try {
                          snapshot = await store.open(row.title);
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(s.loadFailed)),
                            );
                          }
                          return;
                        }
                        if (context.mounted) {
                          Navigator.push(
                            context,
                            MoePageRoute(
                              builder: (_) => DocumentReader(
                                title: row.title,
                                text: snapshot.text,
                                baseUri: snapshot.baseUri,
                                snapshot: snapshot,
                              ),
                            ),
                          );
                        }
                      },
                      trailing: IconButton(
                        tooltip: s.delete,
                        icon: const Icon(LucideIcons.trash2),
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: Text('${s.delete} ${row.title}?'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(c, false),
                                  child: Text(s.cancel),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(c, true),
                                  child: Text(s.delete),
                                ),
                              ],
                            ),
                          );
                          if (ok == true) {
                            await store.remove(row.title);
                            await (await SharedPreferences.getInstance())
                                .remove(store.positionKey(row.title));
                            if (mounted) setState(() => future = store.list());
                          }
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class ReaderButton extends ConsumerWidget {
  const ReaderButton({
    super.key,
    required this.title,
    required this.text,
    this.baseUri,
  });
  final Uri? baseUri;
  final String title, text;
  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    tooltip: ref.watch(appPreferencesProvider).strings.isZh
        ? '打开阅读器'
        : 'Open reader',
    icon: const Icon(LucideIcons.bookOpen, size: 20),
    onPressed: () => Navigator.push(
      context,
      MoePageRoute(
        builder: (_) =>
            DocumentReader(title: title, text: text, baseUri: baseUri),
      ),
    ),
  );
}

class DocumentReader extends ConsumerStatefulWidget {
  const DocumentReader({
    super.key,
    required this.title,
    required this.text,
    this.baseUri,
    this.snapshot,
  });
  final Uri? baseUri;
  final DocumentSnapshot? snapshot;
  final String title, text;
  @override
  ConsumerState<DocumentReader> createState() => _DocumentReaderState();
}

class _DocumentReaderState extends ConsumerState<DocumentReader> {
  final controller = ScrollController();
  final keys = <GlobalKey>[];
  late final store = DocumentStore(ref.read(authProvider).activeLogin ?? '');
  late final positionKey = store.positionKey(widget.title);
  bool saving = false;
  late final sections = splitDocument(widget.text);
  @override
  void initState() {
    super.initState();
    keys.addAll(sections.map((_) => GlobalKey()));
    restore();
  }

  Future<void> restore() async {
    final pos = (await SharedPreferences.getInstance()).getDouble(positionKey);
    if (pos != null && mounted && controller.hasClients) {
      controller.jumpTo(pos.clamp(0, controller.position.maxScrollExtent));
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> save(bool zh) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      final stats = await store.save(
        widget.title,
        widget.text,
        baseUri: widget.baseUri,
        dark: Theme.of(context).brightness == Brightness.dark,
      );
      final count = stats.total == 0
          ? ''
          : ' · ${stats.saved}/${stats.total} ${zh ? "张图片" : "images"}';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text((zh ? '已保存至离线文档' : 'Saved offline') + count)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(zh ? '保存失败' : 'Save failed')));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final zh = ref.watch(appPreferencesProvider).strings.isZh;
    return Scaffold(
      appBar: MoeBar(
        title: widget.title.split('/').last,
        actions: [
          if (sections.any((v) => v.title != null))
            MoeAction(LucideIcons.list, zh ? '目录' : 'Contents', () async {
              final index = await showMoeSheet<int>(
                context,
                Builder(
                  builder: (c) => ListView(
                    children: [
                      for (final (i, section) in sections.indexed)
                        if (section.title != null)
                          ListTile(
                            contentPadding: EdgeInsets.only(
                              left: 16 + section.level * 10,
                            ),
                            title: Text(section.title!),
                            onTap: () => Navigator.pop(c, i),
                          ),
                    ],
                  ),
                ),
              );
              if (mounted &&
                  index != null &&
                  keys[index].currentContext != null) {
                Scrollable.ensureVisible(
                  keys[index].currentContext!,
                  duration: const Duration(milliseconds: 200),
                );
              }
            }),
          if (widget.snapshot == null)
            MoeAction(
              saving ? LucideIcons.loader : LucideIcons.download,
              zh ? '离线保存' : 'Save offline',
              () => save(zh),
            ),
        ],
      ),
      body: NotificationListener<ScrollEndNotification>(
        onNotification: (n) {
          if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
            final key = positionKey, value = n.metrics.pixels;
            SharedPreferences.getInstance().then(
              (prefs) => prefs.setDouble(key, value),
            );
          }
          return false;
        },
        child: SingleChildScrollView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 64),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, section) in sections.indexed)
                YumehubMarkdownView(
                  key: keys[i],
                  data: section.body,
                  offlineImages: widget.snapshot?.images,
                  imageDark: widget.snapshot?.dark,
                  baseUri: widget.baseUri,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

typedef DocumentSection = ({String? title, int level, String body});
List<DocumentSection> splitDocument(String text) {
  final result = <DocumentSection>[];
  final lines = <String>[];
  String? title, fence;
  int level = 0;
  void flush() {
    if (lines.isNotEmpty) {
      result.add((title: title, level: level, body: lines.join('\n')));
    }
    lines.clear();
  }

  final marker = RegExp(r'^ {0,3}(`{3,}|~{3,})'),
      heading = RegExp(r'^ {0,3}(#{1,6})\s+(.+)$');
  for (final line in const LineSplitter().convert(text)) {
    final f = marker.firstMatch(line)?[1];
    if (fence != null) {
      if (line.trim().startsWith(fence) &&
          line.trim().replaceAll(fence[0], '').isEmpty) {
        fence = null;
      }
    } else if (f != null) {
      fence = f;
    } else {
      final h = heading.firstMatch(line);
      if (h != null) {
        flush();
        title = h[2];
        level = h[1]!.length;
      }
    }
    lines.add(line);
  }
  flush();
  return result;
}
