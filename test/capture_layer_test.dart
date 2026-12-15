import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyro/core/theme/vyro_theme.dart';
import 'package:vyro/features/capture/presentation/vyro_capture_layer.dart';

/// Regression: after saving a link and closing the Capture layer, the rest of
/// the app must stay usable (the layer must never keep intercepting taps).
class _Host extends StatefulWidget {
  const _Host();

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  bool open = false;
  bool tickers = true;
  int taps = 0;

  void update(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: TickerMode(
        enabled: tickers,
        child: Stack(
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: TextButton(
                key: const Key('behind'),
                onPressed: () => setState(() => taps++),
                child: Text('taps $taps'),
              ),
            ),
            Positioned.fill(
              child: VyroCaptureLayer(
                open: open,
                onClose: () => setState(() => open = false),
                capture: const TextField(key: Key('field')),
                queue: const SizedBox(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void main() {
  Widget app() => MaterialApp(theme: VyroTheme.dark, home: const _Host());

  testWidgets('closed layer lets taps through', (tester) async {
    await tester.pumpWidget(app());
    final state = tester.state<_HostState>(find.byType(_Host));

    state.update(() => state.open = true);
    await tester.pumpAndSettle();
    state.update(() => state.open = false);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('behind')));
    await tester.pump();
    expect(state.taps, 1);
  });

  testWidgets('closing while the ticker is muted does not freeze the layer', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    final state = tester.state<_HostState>(find.byType(_Host));

    state.update(() => state.open = true);
    await tester.pumpAndSettle();

    // Another route covers the screen right as the layer closes.
    state.update(() {
      state.tickers = false;
      state.open = false;
    });
    await tester.pump();
    state.update(() => state.tickers = true);
    await tester.pump();

    await tester.tap(find.byKey(const Key('behind')));
    await tester.pump();
    expect(state.taps, 1);
  });

  testWidgets('closing releases focus from the pasted-link field', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    final state = tester.state<_HostState>(find.byType(_Host));

    state.update(() => state.open = true);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.hasPrimaryFocus, isTrue);

    state.update(() => state.open = false);
    await tester.pumpAndSettle();

    final focusedContext = FocusManager.instance.primaryFocus?.context;
    final stillInField =
        focusedContext?.findAncestorWidgetOfExactType<TextField>() != null ||
        focusedContext?.widget is EditableText;
    expect(stillInField, isFalse);
  });
}
