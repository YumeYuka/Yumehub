import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html;
import 'package:yumehub/data/models/github_models.dart';

/// A public profile exposes dates and counts but not the per-type breakdown.
/// Never send API credentials with a web request.
Future<ContributionCalendar?> publicCalendar(String login, int? year) async {
  final uri = Uri.https(
    'github.com',
    '/users/${Uri.encodeComponent(login)}/contributions',
    year == null ? null : {'from': '$year-01-01', 'to': '$year-12-31'},
  );
  final http = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );
  try {
    final response = await http.getUri<String>(
      uri,
      options: Options(
        responseType: ResponseType.plain,
        headers: {'Accept-Language': 'en-US'},
      ),
    );
    return compute(parsePublicCalendar, response.data ?? '');
  } finally {
    http.close();
  }
}

ContributionCalendar? parsePublicCalendar(String source) {
  final doc = html.parseFragment(source);
  final tips = {
    for (final tip in doc.querySelectorAll('tool-tip[for]'))
      tip.attributes['for']: tip.text.trim(),
  };
  final number = RegExp(r'^([0-9,]+)\s+contributions?\b', caseSensitive: false);
  final byDate = <String, ContributionDay>{};
  for (final cell in doc.querySelectorAll('[data-date][data-level]')) {
    final date = cell.attributes['data-date']!;
    final level = int.tryParse(cell.attributes['data-level']!);
    if (level == null || DateTime.tryParse(date) == null) continue;
    final text = tips[cell.id] ?? '';
    final count = int.tryParse(
      number.firstMatch(text)?[1]?.replaceAll(',', '') ?? '',
    );
    if (count == null && level > 0) return null;
    byDate[date] = ContributionDay(date: date, count: count ?? 0, level: level);
  }
  if (byDate.isEmpty) return null;
  final weeks = <List<ContributionDay>>[];
  var total = 0;
  for (final date in byDate.keys.toList()..sort()) {
    if (weeks.isEmpty || DateTime.parse(date).weekday == DateTime.sunday) {
      weeks.add([]);
    }
    weeks.last.add(byDate[date]!);
    total += byDate[date]!.count;
  }
  return ContributionCalendar(
    totalContributions: total,
    weeks: weeks,
    hasBreakdown: false,
  );
}
