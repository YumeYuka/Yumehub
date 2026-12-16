import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';

/// Standard Slider handles accessibility and pointer input. The visual track
/// extends past both ends of the thumb's travel, as in GlasmioSlider.
class MoeSlider extends ConsumerWidget {
  const MoeSlider({
    super.key,
    required this.label,
    required this.value,
    required this.color,
    required this.onChanged,
    this.min = 0,
    this.semanticFormatterCallback,
  }) : assert(min < 1 && value >= min && value <= 1);

  final String label;
  final double value, min;
  final Color color;
  final ValueChanged<double>? onChanged;
  final SemanticFormatterCallback? semanticFormatterCallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final solid = ref.watch(
      appPreferencesProvider.select((p) => p.reduceTransparency),
    );
    final tint = dark ? const Color(0x5c787880) : const Color(0x33787878);
    final track = solid
        ? Color.alphaBlend(tint, YumehubColors.elevatedBackground(dark))
        : tint;
    final progress = (value - min) / (1 - min);
    return SizedBox(
      height: 40,
      child: Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          SizedBox(
            height: 6,
            width: double.infinity,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: track,
              ),
              child: FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: progress,
                heightFactor: 1,
                child: DecoratedBox(
                  key: const ValueKey('moe-slider-fill'),
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    color: color,
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional(progress * 2 - 1, 0),
            child: Opacity(
              opacity: onChanged == null ? .45 : 1,
              child: Container(
                width: 37,
                height: 24,
                decoration: const ShapeDecoration(
                  color: Colors.white,
                  shape: StadiumBorder(
                    side: BorderSide(color: Color(0x1f000000)),
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Semantics(
              label: label,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 0,
                  overlayShape: SliderComponentShape.noOverlay,
                  thumbShape: SliderComponentShape.noThumb,
                ),
                child: Slider(
                  padding: const EdgeInsets.symmetric(horizontal: 18.5),
                  min: min,
                  value: value,
                  onChanged: onChanged,
                  semanticFormatterCallback: semanticFormatterCallback,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
