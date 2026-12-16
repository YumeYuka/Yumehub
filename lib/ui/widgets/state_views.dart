import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';

class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CupertinoActivityIndicator(radius: 13),
          if (message != null) ...[
            const SizedBox(height: 12),
            Text(
              message!,
              style: TextStyle(
                fontSize: 13,
                color: YumehubColors.secondaryText(
                  Theme.of(context).brightness == Brightness.dark,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ErrorRetryView extends StatelessWidget {
  const ErrorRetryView({
    super.key,
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.exclamationmark_circle,
              size: 40,
              color: YumehubColors.errorColor(isDark),
            ),
            const SizedBox(height: 12),
            Text(
              message.startsWith('DioException') ||
                      message.contains('SocketException')
                  ? (Localizations.localeOf(context).languageCode == 'zh'
                        ? '暂时无法加载，请检查网络后重试'
                        : 'Unable to load. Check your connection and try again.')
                  : message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: YumehubColors.secondaryText(isDark),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: onRetry,
              child: Text(retryLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyStateView extends StatelessWidget {
  const EmptyStateView({
    super.key,
    required this.message,
    this.icon = CupertinoIcons.tray,
  });

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 40,
              color: YumehubColors.tertiaryText(isDark),
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: YumehubColors.secondaryText(isDark),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
