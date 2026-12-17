import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remote/main.dart' as app;
import 'package:remote/model.dart';
import 'package:remote/handset.dart';

final code = base64Encode(
  utf8.encode(
    jsonEncode({
      'ver': '2',
      'num': 1,
      'lv': [0],
      'data0': 'AQIDBA==',
    }),
  ),
);
Obj legacy() => {
  'name': 'Portón',
  'buttons': [button('Accionar', true, code)..['fav'] = true],
};

void main() {
  test('Migración una vez sin borrar ediciones ni exportar IDs', () {
    final a = legacy(), b = legacy()..['name'] = 'Ventilador';
    expect(prepareLibrary([a, b]), true);
    final gate = a['buttons'][0];
    expect(gate['times'], 4);
    expect(b['buttons'][0]['times'], 1);
    final id = gate['id'];
    expect(id, isNot(b['buttons'][0]['id']));
    gate['times'] = 1;
    expect(prepareLibrary([a, b]), false);
    expect(gate['times'], 1);
    expect(gate['id'], id);
    final copy = remoteData(a);
    expect(copy['buttons'][0]['id'], null);
    expect(copy['buttons'][0]['fav'], null);
    final restored = parseRemote(copy);
    prepareLibrary([restored]);
    expect(restored['buttons'][0]['times'], 1);
    expect(restored['buttons'][0]['id'], isNot(id));
  });
  testWidgets(
    'Portón directo. Reabrir la app no emite. Un toque pide cuatro repeticiones en una sola orden.',
    (t) async {
      final calls = <MethodCall>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(app.bridge, (
        m,
      ) async {
        calls.add(m);
        switch (m.method) {
          case 'load':
            return [
              jsonEncode([legacy()]),
              'demo',
              '',
              'false',
            ];
          case 'check':
            return '192.168.0.22';
          case 'take':
            return true;
          case 'pin':
            return true;
          case 'send':
            return 'Simulación';
          default:
            return null;
        }
      });
      await t.pumpWidget(const MaterialApp(home: app.Home()));
      await t.pumpAndSettle();
      final saved = jsonDecode(
        calls.firstWhere((m) => m.method == 'save').arguments['text'],
      );
      expect(saved[0]['buttons'][0]['times'], 4);
      expect(calls.where((m) => m.method == 'send'), isEmpty);
      await t.tap(find.byTooltip('Crear widget'));
      await t.pumpAndSettle();
      expect(
        calls.firstWhere((m) => m.method == 'pin').arguments['id'],
        saved[0]['buttons'][0]['id'],
      );
      await t.tap(find.text('Accionar'));
      await t.pumpAndSettle();
      final data = calls.where((m) => m.method == 'send').single.arguments;
      expect(data['times'], 4);
      expect(data['code'], code);
      expect(find.textContaining('Confirmar envío'), findsNothing);
    },
  );
  testWidgets(
    'Mando de TV a 340 dp. Las teclas libres solo solicitan aprendizaje.',
    (t) async {
      t.view.physicalSize = const Size(340, 790);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      String? action;
      int sent = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                Handset(
                  remote: {
                    'name': 'TV',
                    'buttons': [
                      {'rf': false, 'name': 'Vol +'},
                    ],
                  },
                  onTap: (_) => sent++,
                  onHold: (_) {},
                  onLearn: (s) => action = s,
                  onWidget: () {},
                  onEdit: () {},
                  onSource: () {},
                  source: 'Teléfono',
                  sending: false,
                  connected: true,
                ),
              ],
            ),
          ),
        ),
      );
      await t.tap(find.bySemanticsLabel('Aprender OK'));
      await t.pumpAndSettle();
      expect(action, 'OK');
      expect(sent, 0);
      await t.tap(find.bySemanticsLabel('Vol +'));
      await t.pumpAndSettle();
      expect(sent, 1);
      expect(t.takeException(), isNull);
    },
  );
}
