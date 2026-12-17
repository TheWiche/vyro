import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/services/settings_service.dart';
import 'package:vyro/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('App smoke test - VYRO loads correctly with 3 dock tabs', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    ReceiveSharingIntent.setMockValues(
      initialMedia: [],
      mediaStream: const Stream.empty(),
    );

    await tester.pumpWidget(const VyroApp(initialThemeMode: ThemeMode.dark));
    await tester.pumpAndSettle();

    expect(find.text('VYRO'), findsWidgets);
    expect(find.text('Descubrir'), findsWidgets);
    expect(find.text('Colección'), findsOneWidget);
    expect(find.text('Descargas'), findsOneWidget);
  });
}
