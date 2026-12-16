import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class DeviceFiles {
  static const channel = MethodChannel('yumehub/device');
  static Future<String> directory([String method = 'directory']) async =>
      Platform.isAndroid
      ? await channel.invokeMethod<String>(method) ?? 'Download/Yumehub'
      : 'Files';
  static Future<String?> export(
    File file,
    String filename, {
    String mime = 'application/octet-stream',
    Rect? origin,
  }) async {
    final name = filename.replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_').trim();
    if (['', '.', '..'].contains(name)) {
      throw const FormatException('Invalid filename');
    }
    if (Platform.isAndroid) {
      final cache = await getTemporaryDirectory();
      Directory? staging;
      try {
        // Android only accepts exports from the cache. Offline snapshots live
        // in app support, so stage the requested file, not its whole folder.
        if (!file.path.startsWith('${cache.path}/')) {
          staging = await cache.createTemp('export-');
          file = await file.copy('${staging.path}/asset');
        }
        return await channel.invokeMethod<String>('save', {
          'file': file.path,
          'name': name,
          'mime': mime,
        });
      } finally {
        await staging?.delete(recursive: true);
      }
    }
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: mime)],
        fileNameOverrides: [name],
        sharePositionOrigin: origin,
      ),
    );
    return null;
  }
}

class DownloadAsset extends StatefulWidget {
  const DownloadAsset({
    super.key,
    required this.url,
    required this.name,
    required this.bytes,
    required this.zh,
  });
  final String url, name;
  final int bytes;
  final bool zh;
  @override
  State<DownloadAsset> createState() => _DownloadAssetState();
}

class _DownloadAssetState extends State<DownloadAsset> {
  double? progress;
  CancelToken? cancel;
  @override
  void dispose() {
    cancel?.cancel();
    super.dispose();
  }

  Future<void> download() async {
    if (cancel != null) {
      cancel!.cancel();
      return;
    }
    final token = CancelToken();
    setState(() => cancel = token);
    final http = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 45),
      ),
    );
    Directory? folder;
    final messenger = ScaffoldMessenger.of(context), zh = widget.zh;
    final box = context.findRenderObject() as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    try {
      final url = Uri.parse(widget.url);
      if (url.scheme != 'https' || url.host != 'github.com') {
        throw const FormatException();
      }
      folder = await (await getTemporaryDirectory()).createTemp('release-');
      final file = File('${folder.path}/asset');
      final response = await http.downloadUri(
        url,
        file.path,
        cancelToken: token,
        onReceiveProgress: (count, total) {
          if (mounted && total > 0) {
            setState(() => progress = (count / total).clamp(0, 1));
          }
        },
      );
      if (!mounted || token.isCancelled) return;
      if (widget.bytes > 0 && await file.length() != widget.bytes) {
        throw const FormatException('Incomplete');
      }
      final path = await DeviceFiles.export(
        file,
        widget.name,
        mime:
            response.headers.value('content-type')?.split(';').first ??
            'application/octet-stream',
        origin: origin,
      );
      if (mounted && path != null) {
        messenger.showSnackBar(
          SnackBar(content: Text('${zh ? '已保存至' : 'Saved to'} $path')),
        );
      }
    } catch (_) {
      if (mounted && !token.isCancelled) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              zh
                  ? '下载失败，请检查网络或在设置中重新选择下载目录'
                  : 'Download failed. Check the network and download folder.',
            ),
          ),
        );
      }
    } finally {
      http.close(force: true);
      if (mounted) {
        setState(() {
          cancel = null;
          progress = null;
        });
      }
      if (folder != null) await folder.delete(recursive: true);
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(cancel == null ? Icons.file_download_outlined : Icons.close),
    title: Text(widget.name),
    subtitle: cancel == null ? null : LinearProgressIndicator(value: progress),
    trailing: Text('${(widget.bytes / 1048576).toStringAsFixed(1)} MB'),
    onTap: download,
  );
}
