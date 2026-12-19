import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/ui/widgets/moe_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

const _cell = 13.0, _monthHeight = 22.0;
const _gridHeight = _monthHeight + 7 * _cell;

class Contributions extends ConsumerStatefulWidget {
  const Contributions(this.login, {super.key, this.refresh = 0});
  final int refresh;
  final String login;
  @override
  ConsumerState<Contributions> createState() => _ContributionsState();
}

class _ContributionsState extends ConsumerState<Contributions> {
  int? year;
  ContributionDay? selected;
  late Future<ContributionCalendar?> future;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(Contributions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.login != widget.login) {
      year = null;
      load();
    } else if (oldWidget.refresh != widget.refresh) {
      load();
    }
  }

  void load() {
    selected = null;
    future = ref
        .read(githubClientProvider)
        .getContributionCalendar(widget.login, year: year);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    final accent = Theme.of(context).colorScheme.primary;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = dark
        ? const [
            Color(0xff30363d),
            Color(0xff0e4429),
            Color(0xff006d32),
            Color(0xff26a641),
            Color(0xff39d353),
          ]
        : const [
            Color(0xffebedf0),
            Color(0xff9be9a8),
            Color(0xff40c463),
            Color(0xff30a14e),
            Color(0xff216e39),
          ];
    final small = TextStyle(
      color: YumehubColors.secondaryText(dark),
      fontSize: 10,
    );
    final reduced = MediaQuery.disableAnimationsOf(context);
    final caption = small.copyWith(fontSize: 11);
    return YumehubGroupedSection(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: FutureBuilder<ContributionCalendar?>(
            key: ValueKey((widget.login, year)),
            future: future,
            builder: (context, snap) {
              if (!snap.hasData &&
                  snap.connectionState != ConnectionState.done) {
                // Moe reserves the whole calendar, not a generic document skeleton.
                return SizedBox(
                  height: 244,
                  child: Center(
                    child: SizedBox.square(
                      dimension: 22,
                      child: MoeProgressRing(
                        size: 22,
                        color: accent,
                        semanticsLabel: zh
                            ? '正在加载贡献记录'
                            : 'Loading contributions',
                      ),
                    ),
                  ),
                );
              }
              final data = snap.data;
              if (data == null) {
                return ErrorRetryView(
                  message: zh ? '贡献记录加载失败' : 'Unable to load contributions',
                  retryLabel: s.retry,
                  onRetry: () => setState(() {
                    year = null;
                    load();
                  }),
                );
              }
              final streak = data.streak;
              final recent = zh ? '过去一年' : 'Last year';
              final stats = [
                (data.commits, zh ? '提交' : 'Commits'),
                (data.issues, s.issues),
                (data.pulls, s.pullRequests),
                (data.reviews, zh ? '审查' : 'Reviews'),
              ];
              final summary = selected == null
                  ? (zh
                        ? '活跃 ${streak.active} 天 · 最长连续 ${streak.longest} 天'
                        : '${streak.active} active days · ${streak.longest} day streak')
                  : '${selected!.date} · ${selected!.count} ${zh ? '次贡献' : 'contributions'}';
              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          zh
                              ? '${data.totalContributions} 次贡献'
                              : '${data.totalContributions} contributions',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 17,
                            height: 22 / 17,
                          ),
                        ),
                      ),
                      if (data.years.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            recent,
                            style: TextStyle(
                              color: accent,
                              fontSize: 13,
                              height: 18 / 13,
                            ),
                          ),
                        )
                      else
                        MoeMenuButton<int>(
                          tooltip: zh ? '选择年份' : 'Select year',
                          onSelected: (v) => setState(() {
                            year = v == 0 ? null : v;
                            load();
                          }),
                          entries: [
                            MoeMenuEntry(value: 0, title: recent),
                            for (final y in data.years)
                              MoeMenuEntry(value: y, title: '$y'),
                          ],
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text(
                              '${year ?? recent}  ▾',
                              style: TextStyle(
                                fontSize: 13,
                                height: 18 / 13,
                                color: accent,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  SingleChildScrollView(
                    key: ValueKey(year),
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    child: GestureDetector(
                      onTapUp: (details) {
                        final week = details.localPosition.dx ~/ _cell;
                        final day =
                            ((details.localPosition.dy - _monthHeight) / _cell)
                                .floor();
                        if (week >= data.weeks.length || day < 0 || day >= 7) {
                          return;
                        }
                        for (final d in data.weeks[week]) {
                          if (DateTime.tryParse(d.date)?.weekday.remainder(7) ==
                              day) {
                            setState(() => selected = selected == d ? null : d);
                            break;
                          }
                        }
                      },
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: reduced ? 1 : 0, end: 1),
                        duration: reduced
                            ? Duration.zero
                            : const Duration(milliseconds: 340),
                        curve: Curves.fastOutSlowIn,
                        builder: (context, opacity, child) =>
                            Opacity(opacity: opacity, child: child),
                        child: RepaintBoundary(
                          child: CustomPaint(
                            size: Size(data.weeks.length * _cell, _gridHeight),
                            painter: _CalendarPainter(
                              data,
                              colors,
                              caption,
                              zh,
                              selected,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: Text(summary, style: caption)),
                      Text(zh ? '少' : 'Less', style: small),
                      for (final c in colors)
                        Container(
                          width: 9,
                          height: 9,
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          decoration: BoxDecoration(
                            color: c,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      Text(zh ? '多' : 'More', style: small),
                    ],
                  ),
                  if (data.hasBreakdown) const SizedBox(height: 12),
                  if (data.hasBreakdown)
                    Row(
                      children: [
                        for (final stat in stats)
                          Expanded(
                            child: Column(
                              children: [
                                Text(
                                  '${stat.$1}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 16,
                                  ),
                                ),
                                Text(
                                  stat.$2,
                                  style: small.copyWith(fontSize: 12),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  if (data.hasBreakdown) const SizedBox(height: 4),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CalendarPainter extends CustomPainter {
  const _CalendarPainter(
    this.data,
    this.colors,
    this.style,
    this.zh,
    this.selected,
  );
  final ContributionCalendar data;
  final List<Color> colors;
  final TextStyle style;
  final bool zh;
  final ContributionDay? selected;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final (w, days) in data.weeks.indexed) {
      for (final day in days) {
        final date = DateTime.tryParse(day.date);
        if (date == null) continue;
        final x = w * _cell, y = _monthHeight + date.weekday % 7 * _cell;
        if (date.day == 1 && x < size.width - 22) {
          final label = TextPainter(
            text: TextSpan(
              text: zh ? '${date.month}月' : DateFormat.MMM('en').format(date),
              style: style,
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          label.paint(canvas, Offset(x, 0));
          label.dispose();
        }
        final cell = RRect.fromRectAndRadius(
          Rect.fromLTWH(x + 1, y + 1, _cell - 2, _cell - 2),
          const Radius.circular(2),
        );
        canvas.drawRRect(
          cell,
          paint
            ..style = PaintingStyle.fill
            ..color = colors[day.level.clamp(0, 4)],
        );
        if (selected == day) {
          canvas.drawRRect(
            cell,
            paint
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = style.color!,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_CalendarPainter old) =>
      old.data != data ||
      old.zh != zh ||
      old.selected != selected ||
      old.style != style ||
      old.colors != colors;
}
