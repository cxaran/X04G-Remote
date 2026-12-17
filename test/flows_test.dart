import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remote/main.dart' as app;
import 'package:remote/model.dart';

// Synthetic fixtures. No LAN socket, Android keystore or emitter is used here.
final _ir = base64Encode([40, 35, 148, 17, 48, 2, 48, 2, 48, 2, 48, 2]);
final _rf = base64Encode(
  utf8.encode(
    jsonEncode({
      'ver': '2',
      'num': 1,
      'study_feq': '433.92',
      'data0': 'AQIDBA==',
      'lv': [0],
    }),
  ),
);

class _Device {
  final calls = <MethodCall>[];
  String id = 'l20-demo', library = '', widget = '', unsealed = '';
  bool hasIr = true, fromWidget = false, failSend = false;
  Completer<String>? pending;
  String? carrier;
  Iterable<MethodCall> log(String method) =>
      calls.where((m) => m.method == method);
  List<dynamic> get saved => jsonDecode(library);
  Future<Object?> handle(MethodCall call) async {
    calls.add(call);
    switch (call.method) {
      case 'irPlan':
        if (carrier == null) return null;
        return <int, dynamic>{
          for (final int h in call.arguments['hz'])
            h: {'kind': carrier, 'nearest': 38000},
        };
      case 'load':
        return [library, id, '', hasIr.toString()];
      case 'take':
        final launched = fromWidget;
        fromWidget = false;
        return launched;
      case 'check':
        return '192.168.1.11';
      case 'find':
        return '192.168.1.29';
      case 'profile':
        id = call.arguments['id'];
        return true;
      case 'save':
        library = call.arguments['text'];
        return true;
      case 'widget':
        widget = call.arguments['text'];
        return true;
      case 'learn':
        if (pending != null) return pending!.future;
        return call.arguments['rf'] == true ? _rf : '1$_ir';
      case 'cancel':
        pending?.completeError(
          PlatformException(code: 'cancel', message: 'Cancelado'),
        );
        return null;
      case 'send':
        if (failSend) {
          throw PlatformException(
            code: 'timeout',
            message: 'Resultado incierto',
          );
        }
        return 'Envío simulado';
      case 'phone':
        return 'IR simulado';
      case 'seal':
        return 'XREMOTE1.mock.ciphertext';
      case 'unseal':
        return unsealed;
      case 'share':
        return true;
      default:
        return null;
    }
  }

  Future<void> start(WidgetTester t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      app.bridge,
      handle,
    );
    await t.pumpWidget(MaterialApp(key: UniqueKey(), home: const app.Home()));
    await t.pumpAndSettle();
  }
}

extension _Actions on WidgetTester {
  Future<void> tapLabel(String label, {bool animated = false}) async {
    final target = find.text(label);
    await ensureVisible(target);
    await pump();
    await tap(target);
    if (animated) {
      // Learning keeps a progress bar animating under the result dialog.
      await pump();
      await pump(const Duration(milliseconds: 500));
      await pump(const Duration(milliseconds: 500));
    } else {
      await pumpAndSettle();
    }
  }

  Future<void> field(int index, String text) =>
      enterText(find.byType(TextFormField).at(index), text);
  Future<void> createRemote() async {
    await tapLabel('Nuevo control');
    await field(0, 'Sala');
    await tapLabel('Guardar');
  }

  Future<void> learn(String kind, String name, String value) async {
    await tapLabel('Aprender botón');
    await tapLabel(kind, animated: true);
    expect(find.text('Señal recibida'), findsOneWidget);
    await field(0, name);
    await field(1, value);
    await tapLabel('Guardar');
  }
}

void main() {
  _Device savedIr(int hz, String mode) => _Device()
    ..carrier = mode
    ..library = jsonEncode([
      {
        'name': 'Televisor',
        'source': 'phone',
        'buttons': [button('Audio', false, _ir, hz: hz)],
      },
    ]);
  testWidgets(
    'El emisor recordado mantiene el envío directo con ajuste pequeño',
    (t) async {
      final d = savedIr(38029, 'ADJUST');
      await d.start(t);
      await t.tapLabel('Televisor');
      await t.tapLabel('Audio');
      expect(d.log('irPlan').single.arguments['hz'], [38029]);
      expect(d.log('phone').single.arguments['hz'], 38029);
      expect(d.saved.single['buttons'].single['hz'], 38029);
      expect(d.log('send'), isEmpty);
    },
  );
  testWidgets(
    'El emisor recordado requiere elegir la prueba cada vez y no pasa al L20',
    (t) async {
      final d = savedIr(36045, 'TRIAL');
      await d.start(t);
      await t.tapLabel('Televisor');
      await t.tapLabel('Audio');
      expect(d.log('phone'), isEmpty);
      await t.tapLabel('Probar a 38,000 Hz');
      expect(d.log('phone').single.arguments['trialHz'], 38000);
      expect(d.log('phone').single.arguments['hz'], 36045);
      await t.tapLabel('Audio');
      await t.tapLabel('Cancelar');
      expect(d.log('phone'), hasLength(1));
      expect(d.saved.single['buttons'].single['hz'], 36045);
      expect(d.log('send'), isEmpty);
    },
  );
  testWidgets(
    'Una tecla incompatible guardada permite salir sin ninguna emisión',
    (t) async {
      final d = savedIr(56015, 'UNSUPPORTED');
      await d.start(t);
      await t.tapLabel('Televisor');
      await t.tapLabel('Audio');
      expect(find.text('Enviar IR con teléfono'), findsNothing);
      expect(find.text('Enviar IR con L20'), findsOneWidget);
      await t.tapLabel('Cancelar');
      expect(d.log('phone'), isEmpty);
      expect(d.log('send'), isEmpty);
    },
  );
  testWidgets('La cuenta atrás empieza cuando el L20 confirma que escucha', (
    t,
  ) async {
    final d = _Device()..pending = Completer<String>();
    await d.start(t);
    await t.createRemote();
    await t.tapLabel('Aprender botón');
    await t.tapLabel('Infrarrojo · IR', animated: true);
    expect(find.text('Escuchando'), findsNothing);
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      app.bridge.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('ready', true),
      ),
      (_) {},
    );
    await t.pump();
    expect(find.text('30 s'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    expect(find.text('25 s'), findsOneWidget);
    await t.tapLabel('Cancelar captura');
    expect(find.text('Escuchando'), findsNothing);
    expect(d.log('cancel'), hasLength(1));
    expect(d.log('send'), isEmpty);
    expect(d.log('phone'), isEmpty);
  });

  testWidgets('IR aprendido, guardado y enviado por cada transmisor elegido', (
    t,
  ) async {
    final d = _Device();
    await d.start(t);
    await t.createRemote();
    await t.learn('Infrarrojo · IR', 'Silencio', '40000');
    expect(d.log('learn').single.arguments['rf'], false);
    expect(d.saved.single['buttons'].single['code'], _ir);
    await t.tap(find.bySemanticsLabel('Silencio'));
    await t.pumpAndSettle();
    expect(d.log('phone'), isEmpty);
    await t.tapLabel('Enviar IR con teléfono');
    final payload = d.log('phone').single.arguments;
    expect(payload['hz'], 40000);
    expect(payload['pulses'], [9000, 4500, 560, 560, 560, 560]);
    expect(d.log('send'), isEmpty);
    await t.tap(find.bySemanticsLabel('Silencio'));
    await t.pumpAndSettle();
    await t.tapLabel('Enviar IR con L20');
    expect(d.log('send').single.arguments['code'], _ir);
    expect(d.log('send').single.arguments['rf'], false);
  });

  testWidgets(
    'RF de 433.92 MHz conserva repeticiones y no reintenta un fallo',
    (t) async {
      final d = _Device()..failSend = true;
      await d.start(t);
      await t.createRemote();
      await t.learn('Radio · 433.92 MHz', 'Prueba RF', '4');
      expect(d.log('learn').single.arguments['freq'], '433.92');
      expect(d.saved.single['buttons'].single['times'], 4);
      await t.tapLabel('Prueba RF');
      expect(find.text('Enviar IR con teléfono'), findsNothing);
      expect(d.log('send'), isEmpty);
      await t.tapLabel('Confirmar envío RF · L20 ×4');
      await t.pump(const Duration(seconds: 5));
      expect(d.log('send').single.arguments['times'], 4);
      expect(d.log('send').single.arguments['code'], _rf);
      expect(d.log('phone'), isEmpty);
    },
  );

  testWidgets('Cancelar una captura RF automática no guarda ni transmite', (
    t,
  ) async {
    final d = _Device()..pending = Completer<String>();
    await d.start(t);
    await t.createRemote();
    await t.tapLabel('Aprender botón');
    await t.tapLabel('Radio · Automática', animated: true);
    expect(d.log('learn').single.arguments['freq'], '0');
    await t.tapLabel('Cancelar captura');
    expect(d.log('cancel'), hasLength(1));
    expect(d.saved.single['buttons'], isEmpty);
    expect(d.log('send'), isEmpty);
  });

  testWidgets(
    'Importación RF, favorito persistente y widget sin envío automático',
    (t) async {
      final d = _Device();
      await d.start(t);
      await t.tapLabel('Importar control o perfil');
      await t.field(0, _rf);
      await t.tapLabel('Revisar');
      expect(d.log('save'), isEmpty);
      await t.field(0, 'Oficina');
      await t.tapLabel('Importar');
      await t.tap(find.byTooltip('Favorito del widget'));
      await t.pumpAndSettle();
      expect(d.saved.single['buttons'].single['fav'], true);
      expect(d.widget, 'Oficina · Accionar');
      d.fromWidget = true;
      await d.start(t);
      expect(find.textContaining('Confirmar envío RF'), findsOneWidget);
      expect(d.log('send'), isEmpty);
      await t.tapAt(const Offset(12, 80));
      await t.pumpAndSettle();
      expect(d.log('send'), isEmpty);
    },
  );

  testWidgets(
    'El perfil cifrado solo se aplica tras confirmación y fuerza la búsqueda',
    (t) async {
      final d = _Device()
        ..id = ''
        ..unsealed = jsonEncode({
          'kind': 'L20',
          'id': 'fixture',
          'key': 'fake-01234567890',
        });
      await d.start(t);
      await t.tapLabel('Importar control o perfil');
      await t.field(0, 'XREMOTE1.mock.ciphertext');
      await t.field(1, 'contraseña de prueba');
      await t.tapLabel('Revisar');
      expect(d.log('profile'), isEmpty);
      await t.tapLabel('Vincular');
      expect(d.log('profile').single.arguments['id'], 'fixture');
      expect(d.log('find'), hasLength(1));
      expect(d.log('check'), isEmpty);
      expect(find.textContaining('192.168.1.29'), findsOneWidget);
      expect(d.log('send'), isEmpty);
    },
  );

  testWidgets(
    'Importar sin perfil deja usar IR del teléfono y excluye favoritos al compartir',
    (t) async {
      final d = _Device()
        ..id = ''
        ..unsealed = jsonEncode({
          'version': 1,
          'name': 'TV',
          'buttons': [
            {...button('Volumen', false, _ir), 'fav': true},
          ],
        });
      await d.start(t);
      await t.tapLabel('Importar control o perfil');
      await t.field(0, 'XREMOTE1.mock.ciphertext');
      await t.field(1, 'contraseña de prueba');
      await t.tapLabel('Revisar');
      await t.tapLabel('Importar');
      expect(d.saved.single['buttons'].single['fav'], isNull);
      await t.tapLabel('Volumen');
      expect(find.text('Enviar IR con L20'), findsNothing);
      await t.tapLabel('Enviar IR con teléfono');
      expect(d.log('phone'), hasLength(1));
      expect(d.log('find'), isEmpty);
      expect(d.log('check'), isEmpty);
      await t.tap(find.byTooltip('Favorito del widget'));
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Opciones'));
      await t.pumpAndSettle();
      await t.tapLabel('Compartir control cifrado');
      await t.field(0, 'contraseña de prueba');
      await t.tapLabel('Compartir');
      final body = jsonDecode(d.log('seal').single.arguments['text']);
      expect(body.keys, unorderedEquals(['version', 'name', 'buttons']));
      expect(body['buttons'].single['fav'], isNull);
      expect(d.log('share').single.arguments, {
        'text': 'XREMOTE1.mock.ciphertext',
      });
    },
  );

  testWidgets('Sin emisor del teléfono, la señal IR solo ofrece L20', (
    t,
  ) async {
    final d = _Device()
      ..hasIr = false
      ..library = jsonEncode([
        {
          'name': 'Televisor',
          'buttons': [button('Audio', false, _ir)],
        },
      ]);
    await d.start(t);
    await t.tapLabel('Televisor');
    await t.tapLabel('Audio');
    expect(find.text('Enviar IR con teléfono'), findsNothing);
    expect(find.text('Enviar IR con L20'), findsOneWidget);
    expect(d.log('phone'), isEmpty);
  });

  testWidgets('Se rechaza la importación de una señal RF inválida', (t) async {
    final d = _Device();
    await d.start(t);
    await t.tapLabel('Importar control o perfil');
    await t.field(0, '{"code":"AAAA"}');
    await t.tapLabel('Revisar');
    expect(d.log('save'), isEmpty);
    expect(d.log('send'), isEmpty);
    expect(d.log('profile'), isEmpty);
    expect(find.text('Revisa el formato o la contraseña.'), findsOneWidget);
  });
}
