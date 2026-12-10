import 'package:flutter_test/flutter_test.dart';
import 'package:gaming_hub_x/main.dart';

void main() {
  testWidgets('renders Gaming Hub X home', (tester) async {
    await tester.pumpWidget(const GamingHubApp());
    expect(find.text('GAMING HUB X'), findsOneWidget);
    expect(find.text('ارفع جاهزية لعبك'), findsOneWidget);
  });
}
