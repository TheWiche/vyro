import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/settings/presentation/screens/settings_tab/settings_common_widgets.dart';

/// Every settings row type must share the same icon / text columns and keep
/// its badge vertically centred (the MP3 dropdown used to sit off-axis).
void main() {
  Widget host(double textScale) => MaterialApp(
    theme: VyroTheme.dark,
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: SingleChildScrollView(
          child: Column(
            children: [
              SettingsSwitchTile(
                icon: Icons.contrast_rounded,
                iconColor: Colors.teal,
                title: 'Switch row',
                subtitle: 'sub',
                value: true,
                onChanged: (_) {},
              ),
              SettingsDropdownRow<int>(
                icon: Icons.library_music_rounded,
                iconColor: Colors.teal,
                title: 'Dropdown row',
                subtitle: 'MP3 universal, M4A nativo u OPUS WebM',
                value: 1,
                items: const [
                  DropdownMenuItem(value: 1, child: Text('MP3')),
                  DropdownMenuItem(value: 2, child: Text('M4A')),
                ],
                onChanged: (_) {},
              ),
              SettingsFolderTile(
                icon: Icons.folder_rounded,
                iconColor: Colors.teal,
                title: 'Folder row',
                path: '/storage/emulated/0/Music',
                hasCustomPath: false,
                onReset: null,
                onPick: () {},
                onOpen: () {},
              ),
            ],
          ),
        ),
      ),
    ),
  );

  testWidgets('icon and title share the same x in every row type', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(1.0));

    final xs = [
      for (final t in ['Switch row', 'Dropdown row', 'Folder row'])
        tester.getTopLeft(find.text(t)).dx,
    ];
    expect(xs[1], closeTo(xs[0], 0.5), reason: 'dropdown title x');
    expect(xs[2], closeTo(xs[0], 0.5), reason: 'folder title x');

    final badges = tester
        .widgetList<SettingsIconBadge>(find.byType(SettingsIconBadge))
        .length;
    expect(badges, 3);
    final badgeXs = [
      for (final e in find.byType(SettingsIconBadge).evaluate())
        tester.getTopLeft(find.byWidget(e.widget)).dx,
    ];
    expect(badgeXs[1], closeTo(badgeXs[0], 0.5));
    expect(badgeXs[2], closeTo(badgeXs[0], 0.5));
  });

  testWidgets('dropdown badge is centred on its row', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(1.0));

    final row = find.byType(SettingsDropdownRow<int>);
    final badge = find.descendant(
      of: row,
      matching: find.byType(SettingsIconBadge),
    );
    final dropdown = find.descendant(
      of: row,
      matching: find.byType(DropdownButton<int>),
    );
    final rowCenter = tester.getCenter(row).dy;
    expect(tester.getCenter(badge).dy, closeTo(rowCenter, 1));
    expect(tester.getCenter(dropdown).dy, closeTo(rowCenter, 1));
    expect(tester.getSize(row).height, greaterThanOrEqualTo(72));
  });

  testWidgets('stacked layout (big text) keeps the same text column', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(1.6));
    expect(tester.takeException(), isNull);
    final titleX = tester.getTopLeft(find.text('Dropdown row')).dx;
    final dropX = tester
        .getTopLeft(find.byType(DropdownButton<int>))
        .dx;
    expect(dropX, closeTo(titleX, 1));
  });
}
