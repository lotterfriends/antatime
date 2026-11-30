import 'package:antatime/widgets/value_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pump(WidgetTester tester, double scale) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: ListView(children: [
          ValueTile(
            leading: const Icon(Icons.flag_outlined),
            title: const Text('Erfassungsbeginn'),
            subtitle: const Text('Ab diesem Tag wird das Konto berechnet'),
            trailing: const Text('13.11.2026'),
            onTap: () {},
          ),
          SettingSwitchTile(
            secondary: const Icon(Icons.free_breakfast_outlined),
            title: const Text('Automatische Pause'),
            value: false,
            onChanged: (_) {},
          ),
        ]),
      ),
    ));
  }

  testWidgets('normale Schrift: Symbol links, Wert rechts neben dem Titel',
      (tester) async {
    await pump(tester, 1);
    expect(find.byIcon(Icons.flag_outlined), findsOneWidget);
    expect(find.byIcon(Icons.free_breakfast_outlined), findsOneWidget);
    final title = tester.getRect(find.text('Erfassungsbeginn'));
    final value = tester.getRect(find.text('13.11.2026'));
    expect(value.left, greaterThan(title.right));
  });

  testWidgets('große Schrift: ohne Symbol, Wert unter dem Text',
      (tester) async {
    await pump(tester, 2);
    expect(find.byIcon(Icons.flag_outlined), findsNothing);
    expect(find.byIcon(Icons.free_breakfast_outlined), findsNothing);
    final title = tester.getRect(find.text('Erfassungsbeginn'));
    final value = tester.getRect(find.text('13.11.2026'));
    expect(value.top, greaterThan(title.bottom));
    expect(value.left, title.left);
    expect(find.byType(Switch), findsOneWidget);
  });
}
