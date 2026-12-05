import 'package:antatime/widgets/hours_gauge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const stats = (
    target: Duration(hours: 8),
    worked: Duration(hours: 2),
    credited: Duration.zero,
  );

  test('Vorschau rechnet das Guthaben ein', () {
    const p = HoursPeriod('Heute', Colors.orange, stats,
        applied: Duration(hours: 4));
    expect(p.progress, 0.25);
    expect(p.previewProgress, 0.75);
    expect(p.remainingWith(false), const Duration(hours: 6));
    expect(p.remainingWith(true), const Duration(hours: 2));
    // Mehr Guthaben als Rest: Der Ring ist voll, der Rest sind Überstunden.
    const full = HoursPeriod('Heute', Colors.orange, stats,
        applied: Duration(hours: 10));
    expect(full.previewProgress, 1);
    expect(full.remainingWith(true), const Duration(hours: -4));
  });

  Widget app(Duration balance, {required ValueNotifier<bool> preview}) =>
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: preview,
            builder: (context, on, _) {
              final periods = [
                HoursPeriod('Heute', Colors.orange, stats,
                    applied: BalanceButton.canApply(balance)
                        ? balance
                        : Duration.zero),
              ];
              return Column(
                children: [
                  HoursGauge(
                    periods: periods,
                    visible: true,
                    preview: on,
                    childSize: 120,
                    child: const SizedBox(),
                  ),
                  BalanceButton(
                    balance: balance,
                    active: on,
                    onTap: () => preview.value = !preview.value,
                  ),
                  HoursLegend(periods, preview: on),
                ],
              );
            },
          ),
        ),
      );

  testWidgets('Guthaben antippen wendet es als Vorschau an und wieder ab',
      (tester) async {
    final preview = ValueNotifier(false);
    addTearDown(preview.dispose);
    await tester.pumpWidget(app(const Duration(hours: 4), preview: preview));
    expect(find.text('25 %'), findsOneWidget);
    expect(find.textContaining('noch 6:00 h'), findsOneWidget);

    await tester.tap(find.text('+4:00'));
    await tester.pump();
    // Unterwegs zählen die Prozente mit.
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('25 %'), findsNothing);
    expect(find.text('75 %'), findsNothing);
    // … und das Guthaben zählt herunter.
    expect(find.text('+4:00'), findsNothing);
    expect(find.text('+0:00'), findsNothing);
    await tester.pumpAndSettle();
    expect(preview.value, isTrue);
    expect(find.text('+0:00'), findsOneWidget);
    expect(find.text('75 %'), findsOneWidget);
    expect(
        find.textContaining('+ 4:00 h Stundenkonto · noch 2:00 h'),
        findsOneWidget);

    await tester.tap(find.text('+0:00'));
    await tester.pumpAndSettle();
    expect(find.text('+4:00'), findsOneWidget);
    expect(find.text('25 %'), findsOneWidget);
    expect(find.textContaining('Stundenkonto'), findsNothing);
  });

  testWidgets('Ohne Guthaben wackelt die Zahl nur', (tester) async {
    for (final balance in [Duration.zero, const Duration(hours: -3)]) {
      final preview = ValueNotifier(false);
      addTearDown(preview.dispose);
      await tester.pumpWidget(app(balance, preview: preview));
      final text = find.descendant(
          of: find.byType(BalanceButton), matching: find.byType(Text));
      final rest = tester.getTopLeft(text);

      await tester.tap(text);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.getTopLeft(text).dx, isNot(rest.dx));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(text), rest);
      expect(preview.value, isFalse);
      expect(find.text('25 %'), findsOneWidget);
    }
  });
}
