import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remote/handset.dart';
import 'package:remote/main.dart' as app;
import 'package:remote/model.dart';
import 'package:remote/surface.dart';

// Señales sintéticas. Todas las llamadas de la app se quedan en este canal.
final _rf = base64Encode(
  utf8.encode('{"ver":"2","num":1,"lv":[0],"data0":"AQIDBA=="}'),
);
final _ir = base64Encode([40, 35, 148, 17, 48, 2, 48, 2, 48, 2, 48, 2]);

class _Device {
  final gate = button('Accionar', true, _rf, times: 4)..['fav'] = true;
  final menu = button('Menú', false, _ir);
  final calls = <MethodCall>[];

  Iterable<MethodCall> log(String method) =>
      calls.where((call) => call.method == method);

  void expectNoSignal() {
    expect(log('send'), isEmpty);
    expect(log('phone'), isEmpty);
  }

  Future<void> start(WidgetTester t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 800);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final library = <Obj>[
      {
        'name': 'Portón',
        'buttons': [gate],
      },
      {
        'name': 'Televisión',
        'buttons': [menu],
      },
    ];
    prepareLibrary(library);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(app.bridge, (
      call,
    ) async {
      calls.add(call);
      switch (call.method) {
        case 'load':
          return [jsonEncode(library), 'demo', '', 'true'];
        case 'take':
          return false;
        case 'check':
          return '192.168.1.11';
        case 'listWidgets':
          return [
            {
              'id': 53,
              'description': 'Televisión · Menú',
              'label': 'TV',
              'phone': true,
              'target': menu['id'],
            },
            {
              'id': 27,
              'description': 'Portón · Accionar',
              'label': '',
              'phone': false,
              'target': gate['id'],
            },
          ];
        case 'editWidget':
          return true;
        case 'send':
        case 'phone':
          return 'Envío simulado';
        default:
          return null;
      }
    });
    await t.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        locale: const Locale('es', 'MX'),
        supportedLocales: const [Locale('es', 'MX')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const app.Home(),
      ),
    );
    await t.pumpAndSettle();
    expectNoSignal();
  }
}

extension on WidgetTester {
  Future<void> tapAndSettle(Finder target) async {
    await ensureVisible(target);
    await pumpAndSettle();
    await tap(target);
    await pumpAndSettle();
  }
}

void main() {
  testWidgets('Pantalla compacta, fuente ampliada y nombres largos', (t) async {
    final d = _Device();
    await d.start(t);
    t.view.physicalSize = const Size(320, 640);
    t.platformDispatcher.textScaleFactorTestValue = 1.35;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    await t.tapAndSettle(find.text('Televisión'));
    expect(t.takeException(), isNull);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tapAndSettle(find.byTooltip('Nuevo control'));
    await t.tapAndSettle(find.text('Guardar'));
    expect(find.text('Escribe entre 1 y 60 caracteres.'), findsOneWidget);
    await t.enterText(
      find.byType(TextFormField),
      'Televisor de la habitación junto a la sala principal',
    );
    await t.tapAndSettle(find.widgetWithText(ChoiceChip, 'Botonera'));
    await t.tapAndSettle(find.text('Guardar'));
    final saved = jsonDecode(d.log('save').last.arguments['text']);
    expect(saved.last['layout'], 'Botonera');
    expect(t.takeException(), isNull);
    d.expectNoSignal();
  });
  testWidgets('La búsqueda reconoce mandos y teclas sin escribir las tildes', (
    t,
  ) async {
    final d = _Device();
    await d.start(t);
    await t.tapAndSettle(find.byTooltip('Buscar controles'));
    final input = find.byType(EditableText);
    await t.enterText(input, 'PORTON');
    await t.pumpAndSettle();
    expect(find.text('Portón'), findsOneWidget);
    expect(find.text('Televisión'), findsNothing);
    await t.enterText(input, 'menu');
    await t.pumpAndSettle();
    expect(find.text('Televisión'), findsOneWidget);
    expect(find.text('Portón'), findsNothing);
    await t.tapAndSettle(find.byTooltip('Cerrar búsqueda'));
    expect(input, findsNothing);
    expect(find.text('Televisión'), findsOneWidget);
    expect(find.text('Portón'), findsWidgets);
    d.expectNoSignal();
  });

  testWidgets('Abrir el favorito por nombre y editar su tecla no transmite', (
    t,
  ) async {
    final d = _Device();
    await d.start(t);
    await t.tapAndSettle(find.text('Portón').first);
    expect(find.byType(Handset), findsOneWidget);
    d.expectNoSignal();
    await t.tapAndSettle(find.byTooltip('Editar teclas'));
    final action = find.text('Accionar');
    expect(t.getSemantics(action).label, contains('Editar Accionar'));
    await t.tapAndSettle(action);
    expect(find.text('Editar botón'), findsOneWidget);
    d.expectNoSignal();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tapAndSettle(find.byTooltip('Terminar edición'));
    expect(t.getSemantics(action).label, isNot(contains('Editar Accionar')));
    d.expectNoSignal();
  });

  testWidgets('Accionar desde inicio envía una sola orden al L20', (t) async {
    final d = _Device();
    await d.start(t);
    expect(find.byType(Handset), findsNothing);
    await t.tapAndSettle(find.text('Accionar'));
    final payload = d.log('send').single.arguments;
    expect(payload['code'], _rf);
    expect(payload['times'], 4);
    expect(d.log('phone'), isEmpty);
  });

  testWidgets(
    'Widgets abre el editor de la instancia seleccionada sin emitir',
    (t) async {
      final d = _Device();
      await d.start(t);
      await t.tapAndSettle(find.text('Widgets'));
      expect(d.log('listWidgets'), isNotEmpty);
      expect(d.log('editWidget'), isEmpty);
      await t.tapAndSettle(find.text('Portón · Accionar'));
      expect(d.log('editWidget').single.arguments, {'id': 27});
      d.expectNoSignal();
    },
  );
}
