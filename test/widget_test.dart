import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/main.dart';

void main() {
  testWidgets('YumehubApp boots cleanly', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: YumehubApp()));
    await tester.pump();
    expect(find.byType(YumehubApp), findsOneWidget);
  });
}
