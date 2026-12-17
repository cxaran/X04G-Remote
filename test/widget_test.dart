import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:remote/main.dart' as app;
import 'package:remote/model.dart';

void main() {
  const rf = {
    'ver': '2',
    'num': 1,
    'study_feq': '433.92',
    'data0': 'AQIDBA==',
    'lv': [0],
  };
  test('Windows RF y formato de intercambio', () {
    final b = parseRemote(rf)['buttons'].first;
    expect(jsonDecode(utf8.decode(base64Decode(b['code']))), rf);
    expect(
      parseRemote({
        'version': 1,
        'name': 'Sala',
        'buttons': [b],
      })['buttons'].first,
      b,
    );
    expect(() => parseRemote({...rf, 'num': 2}), throwsFormatException);
    expect(
      () => button('RF', true, b['code'], times: 7),
      throwsFormatException,
    );
  });
  test('Conversión IR en microsegundos', () {
    final code = base64Encode([40, 35, 148, 17, 48, 2, 48, 2, 48, 2, 48, 2]);
    expect(pulses(button('TV', false, '1$code')['code']), [
      9000,
      4500,
      560,
      560,
      560,
      560,
    ]);
    expect(() => pulses('AAAA'), throwsFormatException);
  });
  testWidgets('El widget solicita confirmación RF antes de enviar', (
    tester,
  ) async {
    final b = parseRemote(rf)['buttons'].first..['fav'] = true;
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(app.bridge, (
      MethodCall m,
    ) async {
      calls.add(m.method);
      if (m.method == 'load') {
        return [
          jsonEncode([
            {
              'name': 'Prueba',
              'buttons': [b],
            },
          ]),
          'demo',
          '',
          'false',
        ];
      }
      if (m.method == 'take') return true;
      if (m.method == 'send') return 'Simulación';
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: app.Home()));
    await tester.pumpAndSettle();
    expect(calls.contains('send'), false);
    await tester.tap(find.textContaining('Confirmar envío RF'));
    await tester.pumpAndSettle();
    expect(calls.where((s) => s == 'send').length, 1);
  });
  testWidgets('Pantalla inicial y navegación sin perfil', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      app.bridge,
      (MethodCall m) async =>
          m.method == 'load' ? ['', '', '', 'false'] : false,
    );
    await tester.pumpWidget(const MaterialApp(home: app.Home()));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo control'), findsOneWidget);
    await tester.tap(find.text('Dispositivos'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Widget de inicio'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Widget de inicio'), findsOneWidget);
  });
}
