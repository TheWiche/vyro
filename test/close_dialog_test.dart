import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/shared/navigation/vyro_tv_exit_dialog.dart';

Future<VyroCloseChoice?> _open(
  WidgetTester tester, {
  bool playing = false,
  int downloads = 0,
}) async {
  VyroCloseChoice? result;
  await tester.pumpWidget(
    MaterialApp(
      theme: VyroTheme.buildDark(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result = await showVyroCloseDialog(
                context,
                playing: playing,
                activeDownloads: downloads,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  testWidgets('message mentions playback and downloads', (tester) async {
    await _open(tester, playing: true, downloads: 2);
    expect(
      find.text(
        'La música dejará de sonar y se detendrán 2 descargas en curso si '
        'cierras VYRO.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('plain message when nothing is active', (tester) async {
    await _open(tester);
    expect(find.text('Se cerrará la aplicación.'), findsOneWidget);
  });

  testWidgets('"Seguir aquí" keeps the window open', (tester) async {
    VyroCloseChoice? choice;
    await tester.pumpWidget(
      MaterialApp(
        theme: VyroTheme.buildDark(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => choice = await showVyroCloseDialog(
              context,
              playing: false,
              activeDownloads: 0,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seguir aquí'));
    await tester.pumpAndSettle();
    expect(choice?.close, isFalse);
  });

  testWidgets('"Cerrar" with checkbox reports dontAskAgain', (tester) async {
    VyroCloseChoice? choice;
    await tester.pumpWidget(
      MaterialApp(
        theme: VyroTheme.buildDark(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => choice = await showVyroCloseDialog(
              context,
              playing: false,
              activeDownloads: 0,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No volver a preguntar'));
    await tester.pump();
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(choice?.close, isTrue);
    expect(choice?.dontAskAgain, isTrue);
  });
}
