import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'svg_scene.dart';
import 'svg_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/files/device.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';

class MarkdownImage extends StatefulWidget {
  const MarkdownImage({
    super.key,
    required this.src,
    required this.alt,
    this.link,
    this.width,
    this.localFile,
    this.height,
  });
  final Uri src;
  final File? localFile;
  final String alt;
  final Uri? link;
  final double? width, height;
  @override
  State<MarkdownImage> createState() => _MarkdownImageState();
}

class _ImageFile {
  _ImageFile(this.file, this.svg, this.scene, this.mime, this.name);
  final File file;
  final Uint8List? svg;
  final SvgScene? scene;
  final String mime, name;
  static Future<_ImageFile> load(Uri url, File? local) async {
    final file =
        local ?? await DefaultCacheManager().getSingleFile(url.toString());
    final head = await file
        .openRead(0, 4096)
        .fold<List<int>>([], (b, c) => b..addAll(c));
    final xml = utf8
        .decode(head, allowMalformed: true)
        .contains(RegExp(r'<svg[\s>]', caseSensitive: false));
    final type = xml
        ? 'svg'
        : head.length > 3 && head[0] == 0x89
        ? 'png'
        : head.firstOrNull == 0x47
        ? 'gif'
        : head.firstOrNull == 0x52
        ? 'webp'
        : 'jpeg';
    final mime = xml ? 'image/svg+xml' : 'image/$type';
    final name =
        url.pathSegments.lastOrNull?.replaceAll(
          RegExp(r'[^a-zA-Z0-9_.-]'),
          '_',
        ) ??
        '';
    if (xml && await file.length() > 8 * 1024 * 1024) {
      throw const FormatException('SVG too large');
    }
    final bytes = xml ? await file.readAsBytes() : null;
    SvgScene? scene;
    if (bytes != null) {
      try {
        scene = await compute(
          parseSvgScene,
          utf8.decode(bytes, allowMalformed: true),
        );
      } on FormatException {
        /* Try the standard SVG decoder. */
      }
    }
    return _ImageFile(
      file,
      bytes,
      scene,
      mime,
      '${name.isEmpty || name.startsWith('.') ? 'image' : name.split('.').first}.$type',
    );
  }

  Widget render(Widget fallback, {double? width, double? height}) {
    if (svg == null) {
      return Image.file(
        file,
        width: width,
        height: height,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    if (scene != null) {
      return NativeSvg(scene: scene!, width: width, height: height);
    }
    return SvgPicture.memory(
      svg!,
      width: width,
      height: height,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}

class _MarkdownImageState extends State<MarkdownImage> {
  late Future<_ImageFile> file = _ImageFile.load(widget.src, widget.localFile);
  @override
  void didUpdateWidget(MarkdownImage old) {
    super.didUpdateWidget(old);
    if (old.src != widget.src ||
        old.localFile?.path != widget.localFile?.path) {
      file = _ImageFile.load(widget.src, widget.localFile);
    }
  }

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final retry = InkWell(
      onTap: () {
        final retry = _ImageFile.load(widget.src, widget.localFile);
        setState(() {
          file = retry;
        });
      },
      child: Text(
        '↻ ${widget.alt.isEmpty ? (zh ? '重试' : 'Retry') : widget.alt}',
        style: const TextStyle(fontSize: 12),
      ),
    );
    return FutureBuilder(
      future: file,
      builder: (context, snap) {
        if (snap.hasError) {
          if (kDebugMode) {
            final error = snap.error;
            debugPrint(
              'README image ${widget.src.host}: ${error.runtimeType} ${error is HttpExceptionWithStatus ? error.statusCode : ""}',
            );
          }
          return retry;
        }
        if (!snap.hasData) {
          return SizedBox(
            width: widget.width ?? 50,
            height: widget.height ?? 30,
            child: Center(
              child: SizedBox.square(
                dimension: 15,
                child: MoeProgressRing(
                  size: 15,
                  semanticsLabel: zh ? '加载图片' : 'Loading image',
                ),
              ),
            ),
          );
        }
        final data = snap.data!;
        return Semantics(
          label: widget.alt,
          image: true,
          child: GestureDetector(
            onTap: () => Navigator.push(
              context,
              MoePageRoute(
                builder: (_) =>
                    _Viewer(data, widget.alt, widget.link ?? widget.src),
              ),
            ),
            child: RepaintBoundary(
              child: data.render(
                retry,
                width: widget.width,
                height: widget.height,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Viewer extends StatelessWidget {
  const _Viewer(this.data, this.label, this.link);
  final _ImageFile data;
  final String label;
  final Uri link;
  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    Future<void> export(bool share) async {
      final box = context.findRenderObject() as RenderBox;
      final origin = box.localToGlobal(Offset.zero) & box.size;
      try {
        if (share) {
          await SharePlus.instance.share(
            ShareParams(
              files: [XFile(data.file.path, mimeType: data.mime)],
              fileNameOverrides: [data.name],
              sharePositionOrigin: origin,
            ),
          );
          return;
        }
        final path = await DeviceFiles.export(
          data.file,
          data.name,
          mime: data.mime,
          origin: origin,
        );
        if (context.mounted && path != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${zh ? '已保存至' : 'Saved to'} $path')),
          );
        }
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(zh ? '无法导出图片' : 'Unable to export image')),
          );
        }
      }
    }

    return Scaffold(
      appBar: MoeBar(
        actions: [
          MoeAction(
            LucideIcons.externalLink,
            zh ? '原链接' : 'Open link',
            () => launchUrl(link, mode: LaunchMode.externalApplication),
          ),
          MoeAction(
            LucideIcons.download,
            zh ? '保存' : 'Save',
            () => export(false),
          ),
          MoeAction(
            LucideIcons.share2,
            zh ? '分享' : 'Share',
            () => export(true),
          ),
        ],
      ),
      body: InteractiveViewer(
        minScale: .5,
        maxScale: 8,
        child: Center(
          child: data.render(
            Text(label),
            width: MediaQuery.sizeOf(context).width,
          ),
        ),
      ),
    );
  }
}
