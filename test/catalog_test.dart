import 'dart:convert';
import 'dart:io' show zlib;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remote/catalog_data.dart';
import 'package:remote/handset.dart';
import 'package:remote/main.dart' as app;
import 'package:remote/model.dart';
import 'package:remote/surface.dart';

// Fictional profiles. Neither the Android database nor real emitters are used.
const _index = [
  [12, 'ir', 'Órbita', 'Casa-10', 'Televisión', 'Ejemplo', 3],
  [14, 'profile', 'Cierzo', 'V-6', 'Ventilador', 'Pruebas', 3],
  [16, 'reference', 'Brisa', 'RV-1', 'Persianas y cortinas', 'Pruebas', 2],
  [18, 'ir', 'Nube', 'Polar', 'Aire acondicionado', 'Ejemplo', 102],
];
final _keys = {
  12: [
    ['Entrada', 40000],
    ['Menú', 36000],
    ['Silencio', 38000],
  ],
  14: [
    ['Velocidad', 0],
    ['Giro', 0],
    ['Apagar', 0],
  ],
  16: [
    ['Subir', 0],
    ['Bajar', 0],
  ],
  18: List.generate(102, (i) => ['Frío $i', 38000]),
};

String _code(int i) =>
    base64Encode([40, 35, 148, 17, 48, 2, 48, 2, 48, 2, 48 + i, 2]);

final _captured = base64Encode(
  utf8.encode('{"ver":"2","num":1,"lv":[0],"data0":"AQIDBA=="}'),
);

class _Fixture {
  final events = <MethodCall>[];
  final reads = <MethodCall>[];
  bool corrupt = false, narrow = false, extended = false, noL20 = false;
  Iterable<MethodCall> calls(String method) =>
      events.where((m) => m.method == method);
  Iterable<MethodCall> get emissions =>
      events.where((m) => ['send', 'phone', 'optical'].contains(m.method));
  Iterable<MethodCall> get blocks => reads.where((m) => m.method == 'blocks');
  Obj get saved =>
      (jsonDecode(calls('save').last.arguments['text']) as List).single as Obj;

  Future<Object?> catalog(MethodCall m) async {
    reads.add(m);
    switch (m.method) {
      case 'index':
        return _index;
      case 'keys':
        if (narrow && m.arguments['id'] == 12) {
          return jsonEncode([
            ['Entrada', 38029],
            ['Menú', 36045],
            ['Silencio', 56015],
          ]);
        }
        return jsonEncode(_keys[m.arguments['id']]);
      case 'blocks':
        final n = _keys[m.arguments['id']]!.length;
        return <int, Uint8List>{
          for (final int part in m.arguments['parts'])
            part: Uint8List.fromList(
              zlib.encode(
                utf8.encode(
                  jsonEncode([
                    for (int i = part * 48; i < (part + 1) * 48 && i < n; i++)
                      corrupt ? 'AQ==' : _code(i),
                  ]),
                ),
              ),
            ),
        };
      default:
        throw UnsupportedError(m.method);
    }
  }

  Future<Object?> bridge(MethodCall m) async {
    events.add(m);
    switch (m.method) {
      case 'irPlan':
        if (!narrow) return null;
        return <int, dynamic>{
          for (final int h in m.arguments['hz'])
            h: {
              'kind': switch (h) {
                38029 => 'ADJUST',
                36045 => extended ? 'EXTENDED' : 'TRIAL',
                56015 => 'UNSUPPORTED',
                _ => 'EXACT',
              },
              'nearest': 38000,
            },
        };
      case 'irExtended':
        return extended = m.arguments['enabled'] as bool;
      case 'load':
        if (narrow) {
          return [
            '',
            noL20 ? '' : 'demo',
            '',
            'true',
            'POCO simulado',
            '38000 Hz',
            extended.toString(),
          ];
        }
        return ['', 'demo', '', 'true'];
      case 'check':
        return '192.168.1.20';
      case 'take':
        return false;
      case 'widget':
      case 'save':
        return true;
      case 'learn':
        return _captured;
      case 'phone':
      case 'send':
        return 'Prueba simulada';
      default:
        return null;
    }
  }

  Future<void> start(WidgetTester t, {double width = 390}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, width == 320 ? 660 : 840);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final bus = t.binding.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(app.bridge, bridge);
    bus.setMockMethodCallHandler(catalogChannel, catalog);
    await t.pumpWidget(MaterialApp(theme: appTheme(), home: const app.Home()));
    await t.pumpAndSettle();
    await t.pressText('Catálogo');
    expect(find.text('Infrarrojo'), findsOneWidget);
    expect(find.text('Radio RF'), findsOneWidget);
    expect(find.text('Buscar marca o modelo'), findsOneWidget);
    expect(emissions, isEmpty);
  }
}

extension on WidgetTester {
  Future<void> pressText(String text) async {
    final target = find.text(text);
    await ensureVisible(target);
    await pumpAndSettle();
    await tap(target);
    await pumpAndSettle();
  }

  Future<void> search(String word) async {
    await enterText(find.byType(TextField), word);
    await pumpAndSettle();
  }

  Future<void> previewIR() async {
    await search('orbita CASA10');
    expect(find.text('1 resultado'), findsOneWidget);
    await pressText('Órbita Casa-10');
    expect(find.text('Control infrarrojo'), findsOneWidget);
  }

  Future<void> tryKey(int i) async {
    final target = find.text('Probar').at(i);
    await ensureVisible(target);
    await pumpAndSettle();
    await tap(target);
    await pump();
    await pump(const Duration(milliseconds: 500));
    await pump(const Duration(milliseconds: 500));
  }

  Future<void> chooseEmitter(String label) async {
    await tap(find.text(label));
    await pumpAndSettle();
  }

  Future<void> tryFirst() async {
    final target = find.text('Probar').first;
    await ensureVisible(target);
    await pumpAndSettle();
    await tap(target);
    // The key stays animated while the emitter picker is open.
    await pump();
    await pump(const Duration(milliseconds: 500));
    await pump(const Duration(milliseconds: 500));
    expect(find.text('Enviar IR con teléfono'), findsOneWidget);
    expect(find.text('Enviar IR con L20'), findsOneWidget);
  }
}

void main() {
  testWidgets(
    'El ajuste automático usa la señal original y conserva las tres frecuencias',
    (t) async {
      final f = _Fixture()..narrow = true;
      await f.start(t);
      await t.previewIR();
      expect(f.calls('irPlan').single.arguments['hz'], [38029, 36045, 56015]);
      expect(find.text('Teléfono · 38,029 Hz → 38,000 Hz'), findsOneWidget);
      expect(
        find.text('Algunas teclas están fuera del rango del teléfono.'),
        findsOneWidget,
      );
      await t.tryFirst();
      expect(
        find.textContaining('Ajuste automático de 38,029 Hz a 38,000 Hz'),
        findsOneWidget,
      );
      expect(f.emissions, isEmpty);
      await t.chooseEmitter('Enviar IR con teléfono');
      final args = f.calls('phone').single.arguments;
      expect(args['hz'], 38029);
      expect(args['pulses'], pulses(_code(0)));
      expect(args.containsKey('trialHz'), isFalse);
      await t.pressText('Guardar control');
      await t.pressText('Guardar');
      final keys = (f.saved['buttons'] as List).cast<Obj>();
      expect(keys.map((b) => b['hz']), [38029, 36045, 56015]);
      expect(keys.map((b) => b['code']), [_code(0), _code(1), _code(2)]);
      expect(f.emissions, hasLength(1));
    },
  );

  testWidgets(
    'Una prueba explícita a 38 kHz es de un uso y cancelar no transmite',
    (t) async {
      final f = _Fixture()..narrow = true;
      await f.start(t, width: 320);
      await t.previewIR();
      await t.tryKey(1);
      expect(find.text('Enviar IR con teléfono'), findsNothing);
      expect(find.text('Probar a 38,000 Hz'), findsOneWidget);
      await t.chooseEmitter('Cancelar');
      expect(f.emissions, isEmpty);
      await t.tryKey(1);
      await t.chooseEmitter('Probar a 38,000 Hz');
      final args = f.calls('phone').single.arguments;
      expect(args['hz'], 36045);
      expect(args['trialHz'], 38000);
      expect(args['pulses'], pulses(_code(1)));
      expect(f.calls('irExtended'), isEmpty);
      await t.tryKey(1);
      expect(find.text('Probar a 38,000 Hz'), findsOneWidget);
      await t.chooseEmitter('Cancelar');
      expect(f.emissions, hasLength(1));
    },
  );

  testWidgets(
    'Una frecuencia lejana no fuerza el teléfono ni redirige automáticamente al L20',
    (t) async {
      final f = _Fixture()
        ..narrow = true
        ..extended = true;
      await f.start(t);
      await t.previewIR();
      await t.tryKey(2);
      expect(find.text('Enviar IR con teléfono'), findsNothing);
      expect(find.text('Probar a 38,000 Hz'), findsNothing);
      expect(find.text('Enviar IR con L20'), findsOneWidget);
      await t.chooseEmitter('Cancelar');
      expect(f.emissions, isEmpty);
      await t.tryKey(2);
      await t.chooseEmitter('Enviar IR con L20');
      expect(f.emissions.single.method, 'send');
      expect(f.emissions.single.arguments['hz'], 56015);
      expect(f.emissions.single.arguments['code'], _code(2));
    },
  );

  testWidgets('Sin L20 una tecla de 56 kHz se puede guardar sin emitir', (
    t,
  ) async {
    final f = _Fixture()
      ..narrow = true
      ..noL20 = true;
    await f.start(t);
    await t.previewIR();
    await t.tryKey(2);
    expect(find.text('Enviar IR con teléfono'), findsNothing);
    expect(find.text('Enviar IR con L20'), findsNothing);
    await t.chooseEmitter('Entendido');
    await t.pressText('Guardar control');
    await t.pressText('Guardar');
    expect(f.saved['buttons'].last['hz'], 56015);
    expect(f.emissions, isEmpty);
  });

  testWidgets(
    'Dispositivos guarda la opción ampliada y el catálogo refleja la preferencia',
    (t) async {
      final f = _Fixture()..narrow = true;
      await f.start(t);
      await t.pressText('Dispositivos');
      await t.scrollUntilVisible(find.text('Ajuste ampliado'), 240);
      await t.pressText('Ajuste ampliado');
      expect(f.extended, isTrue);
      expect(f.calls('irExtended').single.arguments['enabled'], isTrue);
      await t.pressText('Catálogo');
      await t.previewIR();
      expect(
        find.text('Ajuste ampliado · 36,045 Hz → 38,000 Hz'),
        findsOneWidget,
      );
      await t.tryKey(1);
      expect(find.text('Enviar IR con teléfono'), findsOneWidget);
      expect(find.text('Probar a 38,000 Hz'), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(f.emissions, isEmpty);
    },
  );

  testWidgets(
    'En 320 dp el catálogo busca sin acentos y guarda solo las teclas IR elegidas',
    (t) async {
      final f = _Fixture();
      await f.start(t, width: 320);
      await t.previewIR();
      await t.pressText('Menú');
      expect(find.text('2 de 3 teclas'), findsOneWidget);
      expect(f.blocks, isEmpty);
      expect(f.emissions, isEmpty);
      await t.pressText('Guardar control');
      expect(f.calls('save'), isEmpty);
      await t.enterText(find.byType(TextFormField), 'Pantalla sala');
      await t.pressText('Guardar');
      expect(f.saved['name'], 'Pantalla sala');
      expect(f.saved['layout'], 'Televisión');
      final buttons = (f.saved['buttons'] as List).cast<Obj>();
      expect(buttons.map((b) => b['name']), ['Entrada', 'Silencio']);
      expect(buttons.map((b) => b['code']), [_code(0), _code(2)]);
      expect(buttons.map((b) => b['hz']), [40000, 38000]);
      expect(buttons.every((b) => b['rf'] == false && b['id'] != null), isTrue);
      expect(f.blocks.single.arguments, {
        'id': 12,
        'parts': [0],
      });
      expect(f.emissions, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'La plantilla de radio conserva nombres y al pulsar + solo ofrece aprendizaje RF',
    (t) async {
      final f = _Fixture();
      await f.start(t);
      await t.pressText('Radio RF');
      await t.pressText('Ventilador');
      await t.pressText('Cierzo V-6');
      expect(find.text('Plantilla RF'), findsOneWidget);
      expect(find.text('Probar'), findsNothing);
      await t.pressText('Apagar');
      await t.pressText('Guardar plantilla');
      await t.pressText('Guardar');
      expect(f.saved['slots'], ['Velocidad', 'Giro']);
      expect(f.saved['buttons'], isEmpty);
      expect(f.saved['layout'], 'Botonera');
      expect(find.byType(Handset), findsOneWidget);
      expect(find.bySemanticsLabel('Aprender Giro'), findsOneWidget);
      expect(find.byIcon(Icons.add_rounded), findsWidgets);
      await t.pressText('Giro');
      expect(find.text('Radio · Automática'), findsOneWidget);
      expect(find.text('Radio · 433.92 MHz'), findsOneWidget);
      expect(find.text('Infrarrojo · IR'), findsNothing);
      expect(f.calls('learn'), isEmpty);
      expect(f.calls('pin'), isEmpty);
      await t.pressText('Radio · 433.92 MHz');
      expect(f.calls('learn').single.arguments, {
        'rf': true,
        'freq': '433.92',
        'times': 1,
      });
      expect(find.text('Señal recibida'), findsOneWidget);
      expect(f.calls('save'), hasLength(1));
      expect(f.emissions, isEmpty);
      await t.pressText('Guardar');
      expect(f.calls('save'), hasLength(2));
      expect(f.saved['buttons'].single['name'], 'Giro');
      expect(f.saved['buttons'].single['rf'], true);
      expect(f.saved['buttons'].single['code'], _captured);
      expect(find.text('1 de 2 teclas'), findsOneWidget);
      expect(find.bySemanticsLabel('Aprender Giro'), findsNothing);
      expect(find.bySemanticsLabel('Aprender Velocidad'), findsOneWidget);
      await t.pressText('Velocidad');
      await t.pressText('Radio · Automática');
      expect(f.calls('learn').last.arguments['freq'], '0');
      expect(f.calls('learn').last.arguments['rf'], true);
      await t.enterText(find.byType(TextFormField).first, 'Velocidad baja');
      await t.pressText('Guardar');
      expect(f.saved['slots'], ['Velocidad baja', 'Giro']);
      expect(find.text('2 de 2 teclas'), findsOneWidget);
      expect(find.text('Velocidad baja'), findsOneWidget);
      expect(f.blocks, isEmpty);
      expect(f.emissions, isEmpty);
    },
  );

  testWidgets(
    'Una referencia RF sin señales nunca ofrece probar ni descarga bloques',
    (t) async {
      final f = _Fixture();
      await f.start(t, width: 320);
      await t.search('Brisa');
      expect(find.text('Sin coincidencias'), findsOneWidget);
      await t.pressText('Buscar en radio RF');
      await t.pressText('Brisa RV-1');
      expect(find.text('Referencia RF'), findsOneWidget);
      expect(find.text('Probar'), findsNothing);
      await t.pressText('Guardar plantilla');
      await t.pressText('Cancelar');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(f.blocks, isEmpty);
      expect(f.calls('save'), isEmpty);
      expect(f.emissions, isEmpty);
    },
  );

  testWidgets(
    'Probar exige elegir emisor y cancelar nunca reproduce la señal',
    (t) async {
      final f = _Fixture();
      await f.start(t);
      await t.previewIR();
      await t.tryFirst();
      expect(f.emissions, isEmpty);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(f.emissions, isEmpty);
      await t.tryFirst();
      expect(f.emissions, isEmpty);
      await t.tap(find.text('Enviar IR con teléfono'));
      await t.pumpAndSettle();
      expect(f.emissions, hasLength(1));
      final args = f.calls('phone').single.arguments;
      expect(args['hz'], 40000);
      expect(args['pulses'], pulses(_code(0)));
      await t.tryFirst();
      expect(f.emissions, hasLength(1));
      await t.tap(find.text('Enviar IR con L20'));
      await t.pumpAndSettle();
      expect(f.emissions, hasLength(2));
      expect(f.calls('send').single.arguments['code'], _code(0));
      expect(f.calls('save'), isEmpty);
    },
  );

  testWidgets(
    'Un mando de clima grande puede guardar una tecla del tercer bloque sin cargar los otros',
    (t) async {
      final f = _Fixture();
      await f.start(t);
      await t.search('Nube');
      await t.pressText('Nube Polar');
      await t.pressText('Quitar todas');
      await t.drag(find.byType(CustomScrollView), const Offset(0, 600));
      await t.pumpAndSettle();
      await t.search('frio 101');
      await t.pressText('Frío 101');
      await t.pressText('Guardar control');
      await t.pressText('Guardar');
      expect(f.blocks.single.arguments, {
        'id': 18,
        'parts': [2],
      });
      expect(f.saved['buttons'].single['code'], _code(101));
      expect(f.emissions, isEmpty);
    },
  );

  testWidgets('Un bloque con una señal inválida no se guarda ni se transmite', (
    t,
  ) async {
    final f = _Fixture()..corrupt = true;
    await f.start(t);
    await t.previewIR();
    await t.pressText('Guardar control');
    await t.pressText('Guardar');
    expect(find.textContaining('No se pudo leer la selección'), findsOneWidget);
    expect(f.calls('save'), isEmpty);
    expect(f.emissions, isEmpty);
  });
}
