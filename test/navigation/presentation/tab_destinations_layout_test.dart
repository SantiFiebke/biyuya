import 'package:biyuya/src/navigation/presentation/tab_destinations.dart';
import 'package:biyuya/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// App theme built without providers/Google Fonts (default text theme).
final ThemeData _appTheme = MaterialTheme(ThemeData.light().textTheme).light();

void _noop(int _) {}

Future<void> _pumpTabBar(WidgetTester tester, double width) async {
  tester.view
    ..physicalSize = Size(width, 800)
    ..devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: _appTheme,
      home: const Scaffold(
        bottomNavigationBar: MainShellTabBar(
          selectedIndex: 0,
          onDestinationSelected: _noop,
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('MainShellTabBar compact layout', () {
    for (final width in [320.0, 360.0, 411.0]) {
      testWidgets(
        'renders all destinations without overflow at ${width.toInt()}dp',
        (tester) async {
          await _pumpTabBar(tester, width);

          // Any clip/wrap overflow surfaces as a rendering exception here.
          expect(tester.takeException(), isNull);
          expect(find.byType(NavigationBar), findsOneWidget);
          for (final destination in kTabDestinations) {
            expect(find.text(destination.label), findsOneWidget);
          }
          // Widest label (5 destinations → ~64dp per slot at 320dp).
          expect(find.text('Movimientos'), findsOneWidget);
        },
      );
    }
  });

  group('nav theme', () {
    test('bar labels are subtle 10sp w500, icons 26/24', () {
      final navTheme = _appTheme.navigationBarTheme;
      final label = navTheme.labelTextStyle!.resolve(const <WidgetState>{})!;

      expect(label.fontSize, 10);
      expect(label.fontWeight, FontWeight.w500);
      expect(
        label.color,
        _appTheme.colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
      );
      expect(
        navTheme.iconTheme!.resolve(const {WidgetState.selected})!.size,
        26,
      );
      expect(navTheme.iconTheme!.resolve(const <WidgetState>{})!.size, 24);
    });

    test('rail labels are 10sp and icons 26/24', () {
      final railTheme = _appTheme.navigationRailTheme;

      expect(railTheme.selectedLabelTextStyle!.fontSize, 10);
      expect(railTheme.unselectedLabelTextStyle!.fontSize, 10);
      expect(railTheme.selectedIconTheme!.size, 26);
      expect(railTheme.unselectedIconTheme!.size, 24);
    });
  });
}
