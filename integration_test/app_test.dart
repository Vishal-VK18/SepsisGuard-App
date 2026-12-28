import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sepsisguard_mobile/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'first launch to unavailable authentication without credentials',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(Guard(prefs: prefs, ready: Future.value(false)));
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip').first);
      await t.pumpAndSettle();
      await t.tap(find.text('Nurse'));
      await t.pumpAndSettle();
      expect(find.text('Sign in'), findsOneWidget);
      expect(prefs.getBool('intro'), true);
      await t.tap(find.text('Sign in'));
      await t.pumpAndSettle();
      expect(find.text('Enter Work email'), findsOneWidget);
    },
  );
}
