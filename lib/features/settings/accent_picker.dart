import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/ui/widgets/moe_slider.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/moe_segmented.dart';

// Grid and swatch values from Glasmio IosColorPicker.
// dart format off
const _grid = <int>[
  0xFFFEFFFE, 0xFFEBEBEB, 0xFFD6D6D6, 0xFFC2C2C2, 0xFFADADAD, 0xFF999999, 0xFF858585, 0xFF707070, 0xFF5C5C5C, 0xFF474747, 0xFF333333, 0xFF000000,
  0xFF00374A, 0xFF011D57, 0xFF11053B, 0xFF2E063D, 0xFF3C071B, 0xFF5C0701, 0xFF5A1C00, 0xFF583300, 0xFF563D00, 0xFF666100, 0xFF4F5504, 0xFF263E0F,
  0xFF004D65, 0xFF012F7B, 0xFF1A0A52, 0xFF450D59, 0xFF551029, 0xFF831100, 0xFF7B2900, 0xFF7A4A00, 0xFF785800, 0xFF8D8602, 0xFF6F760A, 0xFF38571A,
  0xFF016E8F, 0xFF0042A9, 0xFF2C0977, 0xFF61187C, 0xFF791A3D, 0xFFB51A00, 0xFFAD3E00, 0xFFA96800, 0xFFA67B01, 0xFFC4BC00, 0xFF9BA50E, 0xFF4E7A27,
  0xFF008CB4, 0xFF0056D6, 0xFF371A94, 0xFF7A219E, 0xFF99244F, 0xFFE22400, 0xFFDA5100, 0xFFD38301, 0xFFD19D01, 0xFFF5EC00, 0xFFC3D117, 0xFF669D34,
  0xFF00A1D8, 0xFF0061FD, 0xFF4D22B2, 0xFF982ABC, 0xFFB92D5D, 0xFFFF4015, 0xFFFF6A00, 0xFFFFAB01, 0xFFFCC700, 0xFFFEFB41, 0xFFD9EC37, 0xFF76BB40,
  0xFF01C7FC, 0xFF3A87FD, 0xFF5E30EB, 0xFFBE38F3, 0xFFE63B7A, 0xFFFE6250, 0xFFFE8648, 0xFFFEB43F, 0xFFFECB3E, 0xFFFFF76B, 0xFFE4EF65, 0xFF96D35F,
  0xFF52D6FC, 0xFF74A7FF, 0xFF864FFD, 0xFFD357FE, 0xFFEE719E, 0xFFFF8C82, 0xFFFEA57D, 0xFFFEC777, 0xFFFED977, 0xFFFFF994, 0xFFEAF28F, 0xFFB1DD8B,
  0xFF93E3FC, 0xFFA7C6FF, 0xFFB18CFE, 0xFFE292FE, 0xFFF4A4C0, 0xFFFFB5AF, 0xFFFFC5AB, 0xFFFED9A8, 0xFFFDE4A8, 0xFFFFFBB9, 0xFFF1F7B7, 0xFFCDE8B5,
  0xFFCBF0FF, 0xFFD2E2FE, 0xFFD8C9FE, 0xFFEFCafe, 0xFFF9D3E0, 0xFFFFDAD8, 0xFFFFE2D6, 0xFFFEecd4, 0xFFFEF1D5, 0xFFFDFBDD, 0xFFF6FADB, 0xFFDEEED4,
];
const _quick = <int>[
  0xFF34C759, 0xFFFFCC00, 0xFFFF8D28, 0xFFFF383C, 0xFFCB30E0,
  0xFF0088FF, 0xFF6155F5, 0xFFFF2D55, 0xFFAC7F5E,
];
const _spectrum = <int>[
  0xFFFF3B30, 0xFFFF9500, 0xFFFFCC00, 0xFF34C759, 0xFF00C7BE, 0xFF0088FF, 0xFF5856D6, 0xFFAF52DE, 0xFFFF2D55,
];
// dart format on

class AccentPicker extends ConsumerStatefulWidget {
  const AccentPicker({super.key});
  @override
  ConsumerState<AccentPicker> createState() => _AccentPickerState();
}

class _AccentPickerState extends ConsumerState<AccentPicker> {
  int mode = 0;
  late Color color = ref.read(appPreferencesProvider).accentColor;
  int get opaque => color.toARGB32() | 0xff000000;

  void select(Color next) {
    if (color.toARGB32() == next.toARGB32()) return;
    setState(() => color = next);
    ref.read(appPreferencesProvider.notifier).setCustomAccent(next.toARGB32());
  }

  Widget swatch(int argb, {bool dot = false}) {
    final selected = argb == opaque;
    final label = '#${argb.toRadixString(16).substring(2).toUpperCase()}';
    return Semantics(
      key: ValueKey('${dot ? 'quick' : 'palette'}-$label'),
      label: label,
      selected: selected,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => select(Color(argb).withValues(alpha: color.a)),
        child: Container(
          width: dot ? 30 : null,
          height: dot ? 30 : null,
          decoration: BoxDecoration(
            shape: dot ? BoxShape.circle : BoxShape.rectangle,
            color: Color(argb),
            border: !dot && selected && mode == 0
                ? Border.all(width: 3, color: Colors.white)
                : null,
          ),
          child: dot && selected
              ? Center(
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                )
              : null,
        ),
      ),
    );
  }

  Widget channels() {
    Widget channel(String name, double value, Color Function(double) change) =>
        Row(
          children: [
            SizedBox(
              width: 24,
              child: Text(
                name,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              child: MoeSlider(
                label: name,
                color: color,
                value: value,
                onChanged: (v) => select(change(v)),
                semanticFormatterCallback: (v) => '${(v * 255).round()}',
              ),
            ),
          ],
        );
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        channel('R', color.r, (v) => color.withValues(red: v)),
        channel('G', color.g, (v) => color.withValues(green: v)),
        channel('B', color.b, (v) => color.withValues(blue: v)),
      ],
    );
  }

  Widget tiles() => ClipRSuperellipse(
    borderRadius: BorderRadius.circular(16),
    child: mode == 1
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final value in _spectrum) Expanded(child: swatch(value)),
            ],
          )
        : Column(
            children: [
              for (var i = 0; i < 10; i++)
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var j = 0; j < 12; j++)
                        Expanded(child: swatch(_grid[i * 12 + j])),
                    ],
                  ),
                ),
            ],
          ),
  );

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider.select((p) => p.strings));
    final zh = s.isZh;
    final scheme = Theme.of(context).colorScheme;
    final opacity = zh ? '不透明度' : 'Opacity';
    return Column(
      children: [
        MoeSheetHeader(
          zh ? '强调色' : 'Accent color',
          onSave: null,
          showSave: false,
          closeLabel: s.close,
          trailing: MoeAction(
            LucideIcons.pipette,
            zh ? '取色' : 'Pick color',
            () => setState(() => mode = 1),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              MoeSegmented<int>(
                selected: mode,
                items: {
                  0: zh ? '网格' : 'Grid',
                  1: zh ? '光谱' : 'Spectrum',
                  2: zh ? '滑块' : 'Sliders',
                },
                onSelected: (v) => setState(() => mode = v),
              ),
              const SizedBox(height: 16),
              SizedBox(height: 296, child: mode == 2 ? channels() : tiles()),
              const SizedBox(height: 16),
              Text(
                opacity.toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  height: 16 / 12,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: _OpacityTrack(
                      label: opacity,
                      color: color,
                      onChanged: (v) => select(color.withValues(alpha: v)),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Container(
                    constraints: const BoxConstraints(minWidth: 72),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.brightness == Brightness.light
                          ? Colors.white
                          : scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(21),
                    ),
                    child: Text(
                      '${(color.a * 100).round()}%',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 20),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: (MediaQuery.sizeOf(context).width - 32).clamp(
                    310,
                    590,
                  ),
                  child: Row(
                    children: [
                      ClipRSuperellipse(
                        borderRadius: BorderRadius.circular(16),
                        child: CustomPaint(
                          painter: const _SplitPreview(),
                          child: ColoredBox(
                            color: color,
                            child: const SizedBox.square(dimension: 75),
                          ),
                        ),
                      ),
                      const SizedBox(width: 30),
                      Expanded(
                        child: Column(
                          spacing: 15,
                          children: [
                            for (var i = 0; i < 2; i++)
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  for (final value
                                      in _quick.skip(i * 5).take(5))
                                    swatch(value, dot: true),
                                  if (i == 1)
                                    Semantics(
                                      button: true,
                                      label: zh ? '调整 RGB' : 'Adjust RGB',
                                      child: GestureDetector(
                                        onTap: () => setState(() => mode = 2),
                                        child: CircleAvatar(
                                          radius: 15,
                                          backgroundColor:
                                              scheme.brightness ==
                                                  Brightness.light
                                              ? const Color(0xffe5e5ea)
                                              : scheme.surfaceContainerHigh,
                                          child: Icon(
                                            LucideIcons.plus,
                                            size: 17,
                                            color: scheme.onSurface,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _OpacityTrack extends StatelessWidget {
  const _OpacityTrack({
    required this.label,
    required this.color,
    required this.onChanged,
  });
  final String label;
  final Color color;
  final ValueChanged<double> onChanged;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final travel = (box.maxWidth - 34).clamp(1.0, double.infinity);
      void change(Offset local) {
        final t = ((local.dx - 17) / travel).clamp(0.0, 1.0);
        onChanged(rtl ? 1 - t : t);
      }

      return Semantics(
        key: const ValueKey('accent-opacity'),
        label: label,
        slider: true,
        value: '${(color.a * 100).round()}%',
        increasedValue: '${((color.a + .05).clamp(0, 1) * 100).round()}%',
        decreasedValue: '${((color.a - .05).clamp(0, 1) * 100).round()}%',
        onIncrease: () => onChanged((color.a + .05).clamp(0, 1)),
        onDecrease: () => onChanged((color.a - .05).clamp(0, 1)),
        child: GestureDetector(
          onTapUp: (e) => change(e.localPosition),
          onHorizontalDragUpdate: (e) => change(e.localPosition),
          child: SizedBox(
            height: 34,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(17),
                    child: CustomPaint(
                      painter: const _Checkerboard(),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: AlignmentDirectional.centerStart,
                            end: AlignmentDirectional.centerEnd,
                            colors: [
                              color.withValues(alpha: 0),
                              color.withValues(alpha: 1),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                PositionedDirectional(
                  start: color.a * travel,
                  top: 0,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black26,
                          offset: Offset(0, 3),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                    child: SizedBox.square(dimension: 34),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _Checkerboard extends CustomPainter {
  const _Checkerboard();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, paint);
    paint
      ..color = Colors.black
      ..isAntiAlias = false;
    final cell = size.height / 3;
    for (var y = 0; y < 3; y++) {
      for (var x = 1 - y % 2; x * cell < size.width; x += 2) {
        canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Checkerboard oldDelegate) => false;
}

class _SplitPreview extends CustomPainter {
  const _SplitPreview();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, paint);
    final triangle = Path()
      ..lineTo(size.width, 0)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(triangle, paint..color = Colors.black);
  }

  @override
  bool shouldRepaint(_SplitPreview oldDelegate) => false;
}
