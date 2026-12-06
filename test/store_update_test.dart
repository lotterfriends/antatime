import 'package:antatime/update/store_update.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('antatime/update');
  late List<String> calls;
  Object? answer;

  setUp(() {
    calls = [];
    answer = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      final a = answer;
      if (a is PlatformException) throw a;
      return call.method == 'storeCheck' ? a : null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('außerhalb der Play-Variante wird der Store nie gefragt', () async {
    final service = StoreUpdateService(supported: false);
    await service.checkIfDue();
    await service.update();
    expect(calls, isEmpty);
    expect(service.available, isFalse);
    // Tests laufen ohne --flavor play.
    expect(StoreUpdateService.instance.supported, isFalse);
  });

  test('meldet ein Update und fragt nicht ständig nach', () async {
    var now = DateTime(2026, 12, 7, 8);
    var notified = 0;
    final service = StoreUpdateService(supported: true, now: () => now)
      ..addListener(() => notified++);
    await service.checkIfDue();
    expect(service.available, isTrue);
    expect(notified, 1);

    now = now.add(const Duration(hours: 1));
    await service.checkIfDue();
    expect(calls, ['storeCheck']);

    // Inzwischen aktualisiert: Der Hinweis verschwindet.
    answer = false;
    now = now.add(StoreUpdateService.interval);
    await service.checkIfDue();
    expect(calls, ['storeCheck', 'storeCheck']);
    expect(service.available, isFalse);
    expect(notified, 2);
  });

  test('Fehler des Stores: kein Hinweis, später erneut versuchen', () async {
    answer = PlatformException(code: 'check', message: 'nicht aus dem Store');
    final service = StoreUpdateService(supported: true);
    await service.checkIfDue();
    expect(service.available, isFalse);
    answer = true;
    await service.checkIfDue();
    expect(service.available, isTrue);
  });

  test('Aktualisieren übergibt an den Play Store', () async {
    final service = StoreUpdateService(supported: true);
    await service.update();
    expect(calls, ['storeUpdate']);
  });
}
