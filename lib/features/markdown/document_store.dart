import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:path_provider/path_provider.dart';
import 'markup.dart';

String _digest(String value) => sha256.convert(utf8.encode(value)).toString();

typedef DocumentEntry = ({
  String title,
  int size,
  DateTime modified,
  Uri? baseUri,
  int count,
  int total,
});
typedef DocumentSnapshot = ({
  String text,
  Uri? baseUri,
  Map<Uri, File> images,
  bool dark,
});

List<Uri> _images(({String text, Uri? base, bool dark}) request) {
  final result = <Uri>{};
  void visit(md.Node n) {
    if (n is! md.Element) return;
    if (n.tag == 'img') {
      final uri = markdownUri(
        n.attributes['src'] ?? '',
        request.base,
        image: true,
      );
      if (uri != null) result.add(uri);
    } else {
      n.children?.forEach(visit);
    }
  }

  parseMarkup(request.text, request.dark).forEach(visit);
  return result.toList();
}

/// Store only files that the user has already viewed. Saving a README never
/// initiates a second set of HTTP requests to arbitrary third-party hosts.
class DocumentStore {
  DocumentStore(this.login, {this.root, this.cachedFile});
  final String login;
  final Directory? root;
  final Future<File?> Function(Uri uri)? cachedFile;
  String positionKey(String title) =>
      'reader_${_digest('${login.toLowerCase()}/$title')}';
  Future<Directory> _dir() async {
    final base = root ?? await getApplicationSupportDirectory();
    return Directory(
      '${base.path}/documents/${_digest(login.toLowerCase())}',
    ).create(recursive: true);
  }

  Future<File> _file(String title) async =>
      File('${(await _dir()).path}/${_digest(title)}.json');
  static Directory? _folder(File file, Map entry) {
    final id = entry['generation'];
    if (id is! String || !RegExp(r'^\d+$').hasMatch(id)) return null;
    return Directory('${file.path}.$id.assets');
  }

  static Future<void> _cleanup(Directory? folder) async {
    try {
      if (folder != null && await folder.exists()) {
        await folder.delete(recursive: true);
      }
    } on FileSystemException {
      /* a previous generation is never referenced again */
    }
  }

  Future<File?> _cached(Uri uri) async =>
      (await DefaultCacheManager().getFileFromCache(uri.toString()))?.file;
  Future<({int saved, int total})> save(
    String title,
    String text, {
    Uri? baseUri,
    bool dark = false,
  }) async {
    final file = await _file(title);
    final urls = await compute(_images, (
      text: text,
      base: baseUri,
      dark: dark,
    ));
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final tmp = File('${file.path}.$id.tmp');
    final folder = Directory('${file.path}.$id.assets');
    final images = <String>[];
    int bytes = 0;
    Directory? old;
    if (await file.exists()) {
      try {
        final entry = jsonDecode(await file.readAsString());
        if (entry is Map) old = _folder(file, entry);
      } on FormatException {
        /* replace malformed metadata */
      }
    }
    try {
      for (final url in urls.take(120)) {
        try {
          final source = await (cachedFile ?? _cached)(url);
          if (source == null || !await source.exists()) continue;
          final size = await source.length();
          if (size <= 0 ||
              size > 8 * 1024 * 1024 ||
              bytes + size > 40 * 1024 * 1024) {
            continue;
          }
          if (images.isEmpty) await folder.create(recursive: true);
          await source.copy('${folder.path}/${_digest(url.toString())}');
          images.add(url.toString());
          bytes += size;
        } on FileSystemException {
          continue;
        }
      }
      await tmp.writeAsString(
        jsonEncode({
          'title': title,
          'text': text,
          if (baseUri != null) 'base': baseUri.toString(),
          'dark': dark,
          'generation': id,
          'images': images,
          'total': urls.length,
          'bytes': bytes,
        }),
        flush: true,
      );
      await tmp.rename(file.path);
    } catch (_) {
      await _cleanup(folder);
      if (await tmp.exists()) await tmp.delete();
      rethrow;
    }
    await _cleanup(old);
    return (saved: images.length, total: urls.length);
  }

  Future<List<DocumentEntry>> list() async {
    final result = <DocumentEntry>[];
    await for (final file in (await _dir()).list(followLinks: false)) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        final entry = jsonDecode(await file.readAsString());
        final stat = await file.stat();
        if (entry is! Map ||
            entry['title'] is! String ||
            entry['text'] is! String) {
          continue;
        }
        final title = entry['title'] as String;
        if (!file.path.endsWith('/${_digest(title)}.json')) continue;
        result.add((
          title: title,
          modified: stat.modified,
          size: stat.size + (entry['bytes'] is int ? entry['bytes'] as int : 0),
          baseUri: _base(entry),
          count: entry['images'] is List ? (entry['images'] as List).length : 0,
          total: entry['total'] is int ? entry['total'] as int : 0,
        ));
      } on FormatException {
        continue;
      } on FileSystemException {
        continue;
      }
    }
    result.sort((a, b) => b.modified.compareTo(a.modified));
    return result;
  }

  static Uri? _base(Map entry) =>
      entry['base'] is String ? Uri.tryParse(entry['base']) : null;
  Future<DocumentSnapshot> open(String title) async {
    final file = await _file(title);
    final entry = jsonDecode(await file.readAsString()) as Map;
    final folder = _folder(file, entry);
    return (
      text: entry['text'] as String,
      baseUri: _base(entry),
      dark: entry['dark'] == true,
      images: {
        if (folder != null && entry['images'] is List)
          for (final url in (entry['images'] as List).whereType<String>())
            Uri.parse(url): File('${folder.path}/${_digest(url)}'),
      },
    );
  }

  Future<void> remove(String title) async {
    final file = await _file(title);
    final entry = jsonDecode(await file.readAsString()) as Map;
    await file.delete();
    await _cleanup(_folder(file, entry));
  }
}
