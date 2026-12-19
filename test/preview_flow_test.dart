import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import '../integration_test/preview.dart' as preview;

void main() {
  testWidgets(
    'Full preview: switch tabs with pending inbox and dashboard requests',
    (t) async {
      t.view.physicalSize = const Size(1264, 2780);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(preview.previewApp(const Duration(seconds: 3)));
      await t.pumpAndSettle();
      for (final target in [
        LucideIcons.inbox,
        LucideIcons.telescope,
        LucideIcons.inbox,
      ]) {
        await t.tapAt(t.getCenter(find.byIcon(target).last));
        for (var i = 0; i < 26; i++) {
          await t.pump(const Duration(milliseconds: 16));
        }
        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.byType(CardSkeleton), findsWidgets);
      }
      await t.pump(const Duration(milliseconds: 3300));
      await t.pumpAndSettle();
      expect(find.byType(CardSkeleton), findsNothing);
      expect(find.text('Message-UNREAD'), findsOneWidget);
    },
  );
}
