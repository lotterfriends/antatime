import 'package:antatime/widgets/sloth_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Weihnachtsoutfit im Dezember bis zum 2. Weihnachtstag', () {
    expect(isChristmasSeason(DateTime(2026, 11, 30)), isFalse);
    expect(isChristmasSeason(DateTime(2026, 12, 1)), isTrue);
    expect(isChristmasSeason(DateTime(2026, 12, 26, 23, 59)), isTrue);
    expect(isChristmasSeason(DateTime(2026, 12, 27)), isFalse);
    expect(isChristmasSeason(DateTime(2027, 1, 1)), isFalse);
  });

  Future<void> pumpTrigger(WidgetTester tester, DateTime now) {
    return tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SlothTapTrigger(
            now: () => now,
            child: const Text('AnTaTime 1.0.0'),
          ),
        ),
      ),
    ));
  }

  Future<void> tapVersion(WidgetTester tester, int times) async {
    for (var i = 0; i < times; i++) {
      await tester.tap(find.text('AnTaTime 1.0.0'));
      await tester.pump();
    }
  }

  testWidgets('Beim Tippen steht da, wie oft noch – nach einer Pause von vorn',
      (tester) async {
    await pumpTrigger(tester, DateTime(2026, 6, 1));
    double opacity() => tester
        .widget<AnimatedOpacity>(find.byType(AnimatedOpacity))
        .opacity;
    expect(opacity(), 0);

    await tapVersion(tester, 1);
    expect(find.text('Noch 4-mal tippen …'), findsOneWidget);
    expect(opacity(), 1);
    await tapVersion(tester, 3);
    expect(find.text('Noch 1-mal tippen …'), findsOneWidget);

    // Pause: Hinweis blendet aus, der Zähler beginnt von vorn.
    await tester.pump(SlothTapTrigger.idleReset + const Duration(seconds: 1));
    expect(opacity(), 0);
    await tapVersion(tester, 1);
    expect(find.text('Noch 4-mal tippen …'), findsOneWidget);
    expect(find.byType(SlothDrop), findsNothing);
    await tester.pump(SlothTapTrigger.idleReset + const Duration(seconds: 1));
  });

  testWidgets('Fünf Tipper lassen das Faultier herab, danach zählt es neu',
      (tester) async {
    await pumpTrigger(tester, DateTime(2026, 6, 1));

    await tapVersion(tester, 4);
    expect(find.byType(SlothDrop), findsNothing);
    await tapVersion(tester, 1);
    expect(find.byType(SlothDrop), findsOneWidget);
    expect(tester.widget<SlothDrop>(find.byType(SlothDrop)).christmas, isFalse);

    // Während der Animation zählen Tipper nicht.
    await tester.pump(const Duration(seconds: 3));
    await tapVersion(tester, 5);
    expect(find.byType(SlothDrop), findsOneWidget);

    await tester.pump(SlothDrop.duration + const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(SlothDrop), findsNothing);

    // Zähler ist zurückgesetzt: wieder erst beim fünften Tipper.
    await tapVersion(tester, 4);
    expect(find.byType(SlothDrop), findsNothing);
    await tapVersion(tester, 1);
    expect(find.byType(SlothDrop), findsOneWidget);
    await tester.pump(SlothDrop.duration + const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(SlothDrop), findsNothing);
  });

  testWidgets('An Heiligabend trägt das Faultier Mütze und Pulli',
      (tester) async {
    await pumpTrigger(tester, DateTime(2026, 12, 24));
    await tapVersion(tester, 5);
    expect(tester.widget<SlothDrop>(find.byType(SlothDrop)).christmas, isTrue);
    await tester.pump(SlothDrop.duration + const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(SlothDrop), findsNothing);
  });
}
