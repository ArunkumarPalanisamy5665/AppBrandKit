import 'package:example/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('BrandKitExampleApp renders title', (WidgetTester tester) async {
    await tester.pumpWidget(const BrandKitExampleApp());
    expect(find.text('app_brand_kit Runtime Icons'), findsOneWidget);
  });
}
