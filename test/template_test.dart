import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remote/handset.dart';
import 'package:remote/model.dart';

Obj template() => {
  'name': 'Ventilador de prueba',
  'layout': 'Botonera',
  'buttons': <Obj>[],
  'slots': ['Encender', 'Giro', 'Velocidad +', 'Apagar'],
};

Obj synthetic(String name) => button(
  name,
  true,
  base64Encode(utf8.encode('{"ver":"2","num":1,"lv":[0],"data0":"AQIDBA=="}')),
);

Future<void> render(
  WidgetTester t,
  Obj r,
  List<String> events, {
  bool editing = false,
  bool sending = false,
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Handset(
              remote: r,
              editing: editing,
              sending: sending,
              connected: true,
              source: 'L20',
              onTap: (b) => events.add('send ${b['name']}'),
              onHold: (b) => events.add('edit ${b['name']}'),
              onLearn: (s) => events.add('learn $s'),
              onEdit: () => events.add('remote'),
              onWidget: () => events.add('widget'),
              onSource: () => events.add('source'),
            ),
          ],
        ),
      ),
    ),
  );
  if (sending) {
    // The transmission LED keeps animating until the command returns.
    await t.pump(const Duration(milliseconds: 250));
  } else {
    await t.pumpAndSettle();
  }
  expect(t.takeException(), isNull);
}

void main() {
  test('Las plantillas sin señales no generan botones ni IDs al guardar o restaurar', () {
    final r = template();
    expect(prepareLibrary([r]), false);
    final d = parseRemote(jsonDecode(jsonEncode(remoteData(r))));
    expect(d, r);
    expect(identical(d['slots'], r['slots']), false);
    final backup = readBackup(jsonDecode(jsonEncode(backupData([r]))));
    expect(backup.single['slots'], r['slots']);
    expect(backup.single['buttons'], isEmpty);
    expect(prepareLibrary(backup), false);
    final b = synthetic('Giro')..['fav'] = true;
    r['buttons'].add(b);
    prepareLibrary([r]);
    final restored = parseRemote(remoteData(r));
    expect(restored['buttons'], hasLength(1));
    expect(restored['buttons'].single, synthetic('Giro'));
    expect(restored['slots'], r['slots']);
    expect(
      remoteData({'name': 'Otro', 'buttons': <Obj>[]}).containsKey('slots'),
      false,
    );
  });
  test('Valida tamaño, nombres, contenido y duplicados de una plantilla', () {
    final r = remoteData(template());
    for (final invalid in [
      'texto',
      [null],
      ['  '],
      ['X' * 61],
      ['Ángulo', 'angulo '],
      [
        {'name': 'Prueba', 'code': 'a'},
      ],
      List.generate(51, (i) => 'Tecla $i'),
    ]) {
      expect(
        () => parseRemote({...r, 'slots': invalid}),
        throwsFormatException,
      );
    }
    expect(
      parseRemote({
        ...r,
        'slots': List.generate(50, (i) => ' Tecla $i '),
      })['slots'].last,
      'Tecla 49',
    );
  });
  testWidgets(
    'Cada hueco aprende por su nombre, conserva el orden y vuelve al eliminar la señal',
    (t) async {
      final events = <String>[];
      final r = template();
      await render(t, r, events);
      expect(find.text('0 de 4 teclas'), findsOneWidget);
      expect(find.byIcon(Icons.add_rounded), findsNWidgets(4));
      expect(find.text('Aprender'), findsNothing);
      expect(find.text('Accionar'), findsNothing);
      await t.tap(find.bySemanticsLabel('Aprender Giro'));
      expect(events, ['learn Giro']);
      r['buttons'].add(synthetic('giro'));
      r['buttons'].add(synthetic('Encender'));
      await render(t, r, events);
      expect(find.text('2 de 4 teclas'), findsOneWidget);
      expect(find.byIcon(Icons.add_rounded), findsNWidgets(2));
      expect(
        t.getCenter(find.text('Encender')).dx,
        lessThan(t.getCenter(find.text('giro')).dx),
      );
      await t.tap(find.text('giro'));
      expect(events.last, 'send giro');
      await render(t, r, events, editing: true);
      await t.tap(find.text('giro'));
      expect(events.last, 'edit giro');
      r['buttons'].removeAt(0);
      await render(t, r, events);
      await t.tap(find.text('Giro'));
      expect(events, ['learn Giro', 'send giro', 'edit giro', 'learn Giro']);
      expect(find.text('1 de 4 teclas'), findsOneWidget);
      await render(t, r, events, sending: true);
      await t.tap(find.text('Encender'));
      await t.tap(find.text('Apagar'));
      expect(events, hasLength(4));
    },
  );
  testWidgets(
    'Las teclas adicionales e IR no ocupan un hueco de RF y se respeta la fuente ampliada',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 700);
      t.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final events = <String>[];
      final r = template()..['layout'] = 'Automático';
      r['slots'].add('Una función de nombre largo para una pantalla compacta');
      r['buttons'].add(
        button(
          'Apagar',
          false,
          base64Encode([40, 35, 148, 17, 48, 2, 48, 2, 48, 2, 48, 2]),
        ),
      );
      r['buttons'].add(synthetic('Temporizador'));
      await render(t, r, events);
      expect(find.text('0 de 5 teclas'), findsOneWidget);
      expect(find.text('Apagar'), findsNWidgets(2));
      final empty = find.bySemanticsLabel('Aprender Apagar');
      await t.ensureVisible(empty);
      await t.pumpAndSettle();
      await t.tap(empty);
      expect(events, ['learn Apagar']);
      await t.ensureVisible(find.text('Temporizador'));
      await t.pumpAndSettle();
      await t.tap(find.text('Temporizador'));
      expect(events.last, 'send Temporizador');
      expect(t.takeException(), isNull);
    },
  );
}
