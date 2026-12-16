import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';

/// Moe's profile details use their own typography and 60 dp minimum row.
class ProfileDetailRow extends StatelessWidget {
  const ProfileDetailRow({
    super.key,
    required this.title,
    required this.icon,
    this.subtitle,
    this.multiline = false,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final bool multiline;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final secondary = YumehubColors.secondaryText(
      Theme.of(context).brightness == Brightness.dark,
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Icon(icon, size: 22, color: secondary),
            const SizedBox(width: 12),
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: multiline ? null : 1,
                        overflow: multiline ? null : TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          height: 22 / 16,
                          letterSpacing: -.43,
                        ),
                      ),
                      if (subtitle?.isNotEmpty == true) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 18 / 13,
                            letterSpacing: -.08,
                            color: secondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            if (onTap != null)
              Icon(LucideIcons.externalLink, size: 16, color: secondary),
          ],
        ),
      ),
    );
  }
}
