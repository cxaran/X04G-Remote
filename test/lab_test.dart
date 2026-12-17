import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remote/rf_lab.dart';
import 'package:remote/lab_model.dart';
import 'package:remote/surface.dart';
import 'package:remote/main.dart' as app;
import 'package:remote/model.dart';

void main() {
  test('Todas las combinaciones se distinguen y no se confunden con RF', () {
    expect(
      labProfiles.map((p) => p.mask),
      orderedEquals(List.generate(8, (i) => i)),
    );
    for (final p in labProfiles) {
      expect((p.screen ? 1 : 0) + (p.audio ? 2 : 0) + (p.nfc ? 4 : 0), p.mask);
    }
    for (final result in LabResult.values) {
      final fields = {'status': result.name, 'ms': 2234, 'code': 'secret'};
      final row = TrialRow.fromResponse(
        labProfiles.last,
        result != LabResult.manual,
        fields,
      );
      expect(TrialRow.read(jsonEncode([row.values()])).single.result, result);
      expect(TrialRow.report([row]), isNot(contains('secret')));
      expect(
        () => TrialRow.fromResponse(
          labProfiles.last,
          result == LabResult.manual,
          fields,
        ),
        throwsFormatException,
      );
    }
    expect(
      TrialRow.read(
        '[[9,"manual",20,5,"still"],[0,"bad"],[1,"none",5500,1,"still"]]',
      ),
      isEmpty,
    );
    expect(TrialRow.read('no es json'), isEmpty);
  });
  final calls = <MethodCall>[];
  var nfc = 'ready', linked = true, saved = '[]';
  Completer<Object>? pending;
  Future<void> setup(
    WidgetTester t, {
    double width = 385,
    double scale = 1,
  }) async {
    calls.clear();
    t.view.physicalSize = Size(width, 812);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(lab, (m) async {
      calls.add(m);
      switch (m.method) {
        case 'info':
          return {'nfc': nfc, 'linked': linked, 'history': saved};
        case 'record':
          saved = m.arguments['history'];
          return null;
        case 'stop':
          pending?.completeError(PlatformException(code: 'cancelled'));
          return null;
        case 'start':
          if (pending != null) return pending!.future;
          return {
            'status': m.arguments['listen'] ? 'none' : 'manual',
            'ms': 5000,
          };
        default:
          fail('unexpected method ${m.method}');
      }
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(lab, null);
      messenger.setMockMethodCallHandler(app.bridge, null);
      nfc = 'ready';
      linked = true;
      saved = '[]';
      pending = null;
    });
    await t.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 812),
            textScaler: TextScaler.linear(scale),
          ),
          child: const RfLab(),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> click(WidgetTester t, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        finder,
        160,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Todo perfil necesita pulsación individual, sin ningún código ni ruta de envío',
    (t) async {
      await setup(t);
      for (final p in labProfiles) {
        await click(t, find.text(p.tag));
        expect(calls.where((c) => c.method == 'start').length, p.mask);
        await click(t, find.text('Probar ${p.tag} · 5 s'));
        expect(calls.lastWhere((c) => c.method == 'start').arguments, {
          'mask': p.mask,
          'listen': false,
        });
        expect(find.text('Solo teléfono'), findsOneWidget);
        await click(t, find.text('No lo observé'));
        await click(t, find.text('Volver a los perfiles'));
      }
      expect(TrialRow.read(saved), hasLength(8));
      await click(t, find.byTooltip('Historial de pruebas'));
      expect(find.text('Copiar informe'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'A 320 dp con texto ampliado permite P0 y escucha, sin usar NFC',
    (t) async {
      nfc = 'missing';
      await setup(t, width: 320, scale: 1.4);
      await click(t, find.text('P4'));
      expect(find.text('NFC no disponible'), findsOneWidget);
      await click(t, find.text('P0'));
      await click(t, find.text('Escuchar con el L20'));
      await click(t, find.text('Probar P0 · 5 s'));
      expect(calls.singleWhere((c) => c.method == 'start').arguments, {
        'mask': 0,
        'listen': true,
      });
      expect(find.text('Sin captura'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Al cancelar no guarda, no repite y no confunde al L20 ausente', (
    t,
  ) async {
    linked = false;
    pending = Completer<Object>();
    await setup(t);
    expect(
      t.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
      isNull,
    );
    await click(t, find.text('Probar P0 · 5 s'));
    await click(t, find.text('Detener prueba'));
    expect(calls.where((c) => c.method == 'start'), hasLength(1));
    expect(calls.where((c) => c.method == 'stop'), hasLength(1));
    expect(saved, '[]');
  });
  testWidgets('Abrir desde Portón no transmite ni pasa la señal a la página', (
    t,
  ) async {
    await setup(t);
    final regular = <String>[];
    final library = [
      {
        'name': 'Portón',
        'buttons': [
          button(
            'Accionar',
            true,
            base64Encode(
              utf8.encode('{"ver":"2","num":1,"lv":[0],"data0":"AQID"}'),
            ),
          )..['fav'] = true,
        ],
      },
    ];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(app.bridge, (
      m,
    ) async {
      regular.add(m.method);
      if (m.method == 'load') return [jsonEncode(library), '', '', 'false'];
      if (m.method == 'take') return true;
      return null;
    });
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpWidget(MaterialApp(theme: appTheme(), home: const app.Home()));
    await t.pumpAndSettle();
    await click(t, find.text('Prueba RF'));
    await click(t, find.text('Probar P0 · 5 s'));
    expect(
      regular.any((c) => ['send', 'phone', 'learn', 'optical'].contains(c)),
      false,
    );
    expect(calls.singleWhere((c) => c.method == 'start').arguments, {
      'mask': 0,
      'listen': false,
    });
    expect(saved, isNot(contains("AQID")));
  });
}
