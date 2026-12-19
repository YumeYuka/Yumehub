import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.url,
    this.name,
    this.size = 36,
    this.radius,
  });

  final String? url;
  final String? name;
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius ?? size / 2);
    final fallbackLetter = (name != null && name!.isNotEmpty)
        ? name!.characters.first.toUpperCase()
        : '?';

    if (url == null || url!.isEmpty) {
      return _FallbackAvatar(
        letter: fallbackLetter,
        size: size,
        borderRadius: borderRadius,
      );
    }

    return ClipRRect(
      borderRadius: borderRadius,
      child: CachedNetworkImage(
        imageUrl: url!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        fadeInDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        fadeOutDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        placeholder: (_, _) => SkeletonBlock(
          width: size,
          height: size,
          radius: radius ?? size / 2,
        ),
        errorWidget: (_, _, _) => _FallbackAvatar(
          letter: fallbackLetter,
          size: size,
          borderRadius: borderRadius,
        ),
      ),
    );
  }
}

class _FallbackAvatar extends StatelessWidget {
  const _FallbackAvatar({
    required this.letter,
    required this.size,
    required this.borderRadius,
  });

  final String letter;
  final double size;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.18),
        borderRadius: borderRadius,
      ),
      alignment: Alignment.center,
      child: Text(
        letter,
        style: TextStyle(
          color: accent,
          fontSize: size * 0.44,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
