import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';

class YumehubGroupedSection extends StatelessWidget {
  const YumehubGroupedSection({
    super.key,
    this.header,
    this.dividerIndent = 52,
    this.trailing,
    this.footer,
    required this.children,
    this.margin = const EdgeInsets.symmetric(horizontal: 12),
  });

  final String? header;
  final double dividerIndent;
  final Widget? trailing;
  final String? footer;
  final List<Widget> children;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = YumehubColors.elevatedBackground(isDark);
    final secondary = YumehubColors.secondaryText(isDark);

    return Padding(
      padding: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null || trailing != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 7),
              child: Row(
                children: [
                  if (header != null)
                    Expanded(
                      child: Text(
                        header!,
                        style: TextStyle(
                          fontSize: 15,
                          height: 20 / 15,
                          fontWeight: FontWeight.w400,
                          color: secondary,
                        ),
                      ),
                    ),
                  ?trailing,
                ],
              ),
            ),
          Material(
            color: cardColor,
            borderRadius: BorderRadius.circular(26),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 0,
                      thickness: 1,
                      indent: dividerIndent,
                      endIndent: 16,
                      color: YumehubColors.separator(isDark),
                    ),
                  children[i],
                ],
              ],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: Text(
                footer!,
                style: TextStyle(fontSize: 12, color: secondary),
              ),
            ),
        ],
      ),
    );
  }
}

class YumehubListRow extends StatelessWidget {
  const YumehubListRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailingText,
    this.trailing,
    this.showChevron = true,
    this.onTap,
    this.onLongPress,
    this.titleColor,
  });

  final Widget? leading;
  final String title;
  final String? subtitle;
  final String? trailingText;
  final Widget? trailing;
  final bool showChevron;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondary = YumehubColors.secondaryText(isDark);

    final hasSubtitle = subtitle?.isNotEmpty ?? false;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: hasSubtitle ? 68 : 52),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: hasSubtitle ? 12 : 0,
          ),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 8)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        height: 22 / 17,
                        letterSpacing: -.43,
                        fontWeight: FontWeight.w400,
                        color: titleColor,
                      ),
                    ),
                    if (hasSubtitle) ...[
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          height: 20 / 15,
                          letterSpacing: -.23,
                          color: secondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailingText != null && trailingText!.isNotEmpty) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * .42,
                  ),
                  child: Text(
                    trailingText!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      height: 22 / 17,
                      letterSpacing: -.43,
                      color: secondary,
                    ),
                  ),
                ),
              ],
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              if (showChevron && onTap != null) ...[
                const SizedBox(width: 12),
                SizedBox(
                  width: 10,
                  height: 22,
                  child: OverflowBox(
                    maxWidth: 21,
                    child: Icon(
                      CupertinoIcons.chevron_forward,
                      size: 20,
                      color: YumehubColors.tertiaryText(isDark),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class YumehubIconBadge extends StatelessWidget {
  const YumehubIconBadge({
    super.key,
    required this.icon,
    required this.color,
    this.size = 28,
  });

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(size * 0.26),
      ),
      alignment: Alignment.center,
      child: Icon(icon, color: Colors.white, size: size * 0.58),
    );
  }
}
