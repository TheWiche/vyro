import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyro/core/platform/vyro_device.dart';
import 'package:vyro/core/services/settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    VyroDevice.debugIsTv = false;
    VyroDevice.tvMargin = VyroTvMargin.normal;
  });

  Future<EdgeInsets> insetsAt(WidgetTester tester) async {
    late EdgeInsets out;
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            out = VyroDevice.tvSafeInsets(context);
            return const SizedBox();
          },
        ),
      ),
    );
    return out;
  }

  testWidgets('TV keeps only ~2% of the screen clear by default', (
    tester,
  ) async {
    VyroDevice.debugIsTv = true;
    final i = await insetsAt(tester);
    expect(i.left, closeTo(1920 * 0.02, 0.01));
    expect(i.top, closeTo(1080 * 0.025, 0.01));
  });

  testWidgets('margin choices: none / normal / wide (5%)', (tester) async {
    VyroDevice.debugIsTv = true;
    VyroDevice.tvMargin = VyroTvMargin.none;
    expect(await insetsAt(tester), EdgeInsets.zero);
    VyroDevice.tvMargin = VyroTvMargin.wide;
    final wide = await insetsAt(tester);
    expect(wide.left, closeTo(96, 0.01));
    expect(wide.top, closeTo(54, 0.01));
  });

  testWidgets('phones and desktops never get TV insets', (tester) async {
    VyroDevice.tvMargin = VyroTvMargin.wide;
    expect(await insetsAt(tester), EdgeInsets.zero);
  });

  test('the choice persists and parses safely', () async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.instance.initialize();
    expect(SettingsService.instance.getTvMargin(), VyroTvMargin.normal);
    await SettingsService.instance.setTvMargin(VyroTvMargin.wide);
    expect(SettingsService.instance.getTvMargin(), VyroTvMargin.wide);
    expect(VyroTvMargin.parse('garbage'), VyroTvMargin.normal);
  });
}
