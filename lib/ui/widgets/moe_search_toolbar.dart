import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'moe_scaffold.dart';

/// A floating field and a separate close surface, above any system insets.
class MoeSearchToolbar extends StatelessWidget {
  const MoeSearchToolbar({
    super.key,
    required this.input,
    required this.placeholder,
    required this.closeLabel,
    required this.onChanged,
    required this.onClose,
    this.focusNode,
    this.onSubmit,
    this.autofocus = true,
  });

  final TextEditingController input;
  final FocusNode? focusNode;
  final String placeholder, closeLabel;
  final bool autofocus;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    const text = TextStyle(fontSize: 17, height: 22 / 17, letterSpacing: -.43);
    return Row(
      children: [
        Expanded(
          child: MoeGlass(
            child: SizedBox(
              height: 44,
              child: CupertinoSearchTextField(
                controller: input,
                focusNode: focusNode,
                placeholder: placeholder,
                autofocus: autofocus,
                backgroundColor: Colors.transparent,
                prefixIcon: const Icon(LucideIcons.search, size: 16),
                prefixInsets: const EdgeInsetsDirectional.only(start: 12),
                suffixIcon: const Icon(LucideIcons.circleX, size: 18),
                suffixInsets: const EdgeInsetsDirectional.only(end: 12),
                itemColor: YumehubColors.secondaryText(dark),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                style: text.copyWith(color: scheme.onSurface),
                placeholderStyle: text.copyWith(
                  color: YumehubColors.tertiaryText(dark),
                ),
                onChanged: onChanged,
                onSubmitted: (_) {
                  FocusScope.of(context).unfocus();
                  onSubmit?.call();
                },
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        MoeGlass(
          child: SizedBox.square(
            dimension: 44,
            child: IconButton(
              tooltip: closeLabel,
              icon: const Icon(LucideIcons.x, size: 20),
              color: scheme.onSurface,
              onPressed: onClose,
            ),
          ),
        ),
      ],
    );
  }
}
