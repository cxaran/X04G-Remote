import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote/model.dart';
import 'package:remote/main.dart' as app;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final ir = base64Encode([40, 35, 148, 17, 48, 2, 48, 2, 48, 2, 48, 2]);
  final example = {
    'name': 'Ejemplo',
    'buttons': [button('IR', false, ir)..['fav'] = true],
  };
  test('Respaldo portátil no contiene credenciales ni favorito', () {
    final bk = backupData([
      {...example, 'key': 'secreto', 'ip': '192.168.0.77'},
    ]);
    expect(jsonEncode(bk), isNot(contains('secreto')));
    expect(jsonEncode(bk), isNot(contains('192.168')));
    expect(jsonEncode(bk), isNot(contains('fav')));
    expect(readBackup(bk).single['buttons'].first['code'], ir);
    expect(() => readBackup({...bk, 'version': 2}), throwsFormatException);
  });
  testWidgets('Restaurar copia local requiere confirmación, no transmite', (
    t,
  ) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final calls = <MethodCall>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(app.bridge, (
      m,
    ) async {
      calls.add(m);
      switch (m.method) {
        case 'load':
          return ['', '', '', 'false', 'Android 16', ''];
        case 'take':
          return false;
        case 'openFile':
          return 'XREMOTE1.mock.body';
        case 'unseal':
          return jsonEncode(backupData([example]));
        default:
          return true;
      }
    });
    await t.pumpWidget(const MaterialApp(home: app.Home()));
    await t.pumpAndSettle();
    await t.tap(find.text('Abrir archivo local'));
    await t.pumpAndSettle();
    await t.tap(find.text('Descifrar'));
    await t.pumpAndSettle();
    expect(calls.where((m) => m.method == 'save'), isEmpty);
    await t.tap(find.text('Añadir'));
    await t.pumpAndSettle();
    expect(find.text('Ejemplo'), findsOneWidget);
    expect(calls.where((m) => m.method == 'save').length, 1);
    expect(
      calls.where((m) => ['send', 'phone', 'profile'].contains(m.method)),
      isEmpty,
    );
  });
  testWidgets(
    'Diagnóstico óptico exige elegir Probar y no reproduce controles',
    (t) async {
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 2.625;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final calls = <MethodCall>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(app.bridge, (
        m,
      ) async {
        calls.add(m);
        switch (m.method) {
          case 'load':
            return ['', 'demo', '', 'true', 'POCO simulado', '38000–40000 Hz'];
          case 'check':
            return '192.168.0.77';
          case 'take':
            return false;
          default:
            return true;
        }
      });
      await t.pumpWidget(const MaterialApp(home: app.Home()));
      await t.pumpAndSettle();
      await t.tap(find.text('Dispositivos'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Prueba óptica'), 240);
      await t.pumpAndSettle();
      await t.tap(find.text('Prueba óptica'));
      await t.pumpAndSettle();
      expect(calls.where((m) => m.method == 'optical'), isEmpty);
      await t.tap(find.text('Probar'));
      await t.pumpAndSettle();
      expect(calls.where((m) => m.method == 'optical').length, 1);
      expect(calls.where((m) => ['send', 'phone'].contains(m.method)), isEmpty);
    },
  );
}
