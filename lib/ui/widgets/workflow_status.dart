import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';

/// Shared by the Actions list and notification previews (Moe WorkflowRow).
class WorkflowStatusIcon extends StatelessWidget {
  const WorkflowStatusIcon(this.status, {super.key, this.size = 20});
  final String? status;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final muted = YumehubColors.secondaryText(dark);
    final (icon, color) = switch (status?.toUpperCase()) {
      'IN_PROGRESS' => (LucideIcons.circlePlay, colors.primary),
      'ACTIVE' => (LucideIcons.circlePlay, colors.onSurface),
      'SUCCESS' => (LucideIcons.circleCheck, YumehubColors.openGreen(dark)),
      'COMPLETED' => (LucideIcons.circleCheck, muted),
      'FAILURE' ||
      'ERROR' ||
      'TIMED_OUT' ||
      'STARTUP_FAILURE' ||
      'ACTION_REQUIRED' => (LucideIcons.circleX, YumehubColors.closedRed(dark)),
      'QUEUED' ||
      'REQUESTED' ||
      'PENDING' ||
      'WAITING' ||
      'EXPECTED' => (LucideIcons.clock, muted),
      'CANCELLED' ||
      'SKIPPED' ||
      'STALE' ||
      'DELETED' ||
      'DISABLED_FORK' ||
      'DISABLED_INACTIVITY' ||
      'DISABLED_MANUALLY' => (LucideIcons.circleSlash, muted),
      _ => (LucideIcons.circle, muted),
    };
    return Icon(icon, size: size, color: color, semanticLabel: status);
  }
}
