import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remote/main.dart' as app;
import 'package:remote/surface.dart';

// Purely simulated Android calls. These tests use neither a network nor signals.
class _Routes {
  String profile = 'fixture', lan = '192.168.0.77';
  String endpoint = 'https://casa.example.org';
  bool includeEndpoint = true, failEndpoint = false, failClear = false;
  Completer<String>? pendingEndpoint;
  bool enabled = false, away = false, failRemote = false, failSave = false;
  bool failLocal = false;
  Completer<bool>? probe;
  final calls = <MethodCall>[];
  Iterable<MethodCall> log(String method) =>
      calls.where((c) => c.method == method);

  Future<Object?> handle(MethodCall call) async {
    calls.add(call);
    switch (call.method) {
      case 'load':
        return [
          '',
          profile,
          lan,
          'false',
          '',
          '',
          'false',
          enabled.toString(),
          if (includeEndpoint) endpoint,
        ];
      case 'take':
        return false;
      case 'setRemote':
        if (failSave) throw PlatformException(code: 'storage');
        return enabled = call.arguments['enabled'] as bool;
      case 'saveEndpoint':
        if (failEndpoint) {
          throw PlatformException(
            code: 'remote',
            message: 'No se verificó el servidor.',
          );
        }
        return endpoint = pendingEndpoint == null
            ? 'https://nuevo.example.org:8443'
            : await pendingEndpoint!.future;
      case 'clearEndpoint':
        if (failClear) {
          throw PlatformException(
            code: 'storage',
            message: 'No se pudo borrar.',
          );
        }
        endpoint = '';
        enabled = false;
        return true;
      case 'check':
        if (away && enabled && !failRemote) return 'remote';
        if (!away && !failLocal) return lan;
        throw PlatformException(
          code: 'network',
          message: 'No se encontró el L20.',
        );
      case 'testRemote':
        if (failRemote) {
          throw PlatformException(
            code: 'remote',
            message: 'Servidor sin conexión.',
          );
        }
        return probe?.future ?? true;
      case 'ipHint':
        return lan = call.arguments['text'] as String;
      case 'find':
        if (away || failLocal) {
          throw PlatformException(code: 'local', message: 'Sin WiFi de casa.');
        }
        return lan;
      case 'profile':
        enabled = false;
        endpoint = '';
        profile = call.arguments['id'] as String;
        return true;
      default:
        return null;
    }
  }

  Future<void> start(WidgetTester t, {double width = 390}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 820);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(() {
      const forbidden = {'send', 'phone', 'optical', 'learn', 'pin'};
      expect(calls.where((m) => forbidden.contains(m.method)), isEmpty);
    });
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      app.bridge,
      handle,
    );
    await t.pumpWidget(MaterialApp(theme: appTheme(), home: const app.Home()));
    await t.pumpAndSettle();
    await t.pressLabel('Dispositivos');
  }
}

extension on WidgetTester {
  Future<void> pressLabel(String name) async {
    final target = find.text(name);
    if (target.hitTestable().evaluate().isEmpty) {
      await ensureVisible(target);
      await pumpAndSettle();
    }
    await tap(target);
    await pumpAndSettle();
  }

  Future<void> native(String name, Object argument) async {
    await binding.defaultBinaryMessenger.handlePlatformMessage(
      app.bridge.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall(name, argument)),
      (_) {},
    );
    await pumpAndSettle();
  }

  bool get enabled => widget<SwitchListTile>(
    find.widgetWithText(SwitchListTile, 'Ruta alternativa'),
  ).value;
}

void main() {
  testWidgets(
    'Un perfil antiguo sin servidor invita a configurarlo sin habilitar la ruta',
    (t) async {
      final d = _Routes()
        ..includeEndpoint = false
        ..enabled = true;
      await d.start(t);
      expect(find.text('Redes de conexión'), findsOneWidget);
      expect(find.text('Red local'), findsOneWidget);
      expect(find.text('Configurar dirección HTTPS'), findsOneWidget);
      expect(find.text('Probar ruta alternativa'), findsNothing);
      expect(t.enabled, isFalse);
      await t.pressLabel('Ruta alternativa');
      expect(
        find.textContaining('Primero verifica tu servidor.'),
        findsOneWidget,
      );
      final field = t.widget<EditableText>(find.byType(EditableText));
      expect(field.keyboardType, TextInputType.url);
      expect(field.controller.text, isEmpty);
      await t.pressLabel('Probar y guardar');
      expect(find.text('Escribe el dominio de tu servidor.'), findsOneWidget);
      await t.pressLabel('Cancelar');
      expect(d.log('saveEndpoint'), isEmpty);
      expect(d.log('setRemote'), isEmpty);
      expect(d.log('testRemote'), isEmpty);
    },
  );

  testWidgets(
    'Se acepta un dominio con puerto y ruta. La URL normalizada viene de Android',
    (t) async {
      final d = _Routes()..endpoint = '';
      await d.start(t, width: 320);
      t.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      await t.pressLabel('Ruta alternativa');
      const raw = 'Nuevo.example.org:8443/v1/l20';
      await t.enterText(find.byType(TextFormField), raw);
      await t.pressLabel('Probar y guardar');
      expect(d.log('saveEndpoint').single.arguments, {'text': raw});
      expect(t.enabled, isFalse);
      expect(d.log('setRemote'), isEmpty);
      expect(d.log('testRemote'), isEmpty);
      expect(find.text('https://nuevo.example.org:8443'), findsOneWidget);
      expect(
        find.textContaining('El L20 respondió por la ruta alternativa'),
        findsOneWidget,
      );
      await t.pressLabel('Ruta alternativa');
      expect(d.log('setRemote').single.arguments, {'enabled': true});
      expect(t.enabled, isTrue);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'El editor conserva el valor en un error y permite corregirlo sin cambiar el interruptor',
    (t) async {
      final d = _Routes()
        ..enabled = true
        ..away = true
        ..failEndpoint = true;
      await d.start(t);
      await t.pressLabel('Dirección remota');
      expect(
        t.widget<EditableText>(find.byType(EditableText)).controller.text,
        d.endpoint,
      );
      await t.enterText(find.byType(TextFormField), 'https://otro.example.org');
      await t.pressLabel('Probar y guardar');
      expect(find.text('No se verificó el servidor.'), findsOneWidget);
      expect(find.text('https://otro.example.org'), findsOneWidget);
      expect(d.endpoint, 'https://casa.example.org');
      expect(d.log('setRemote'), isEmpty);
      d.failEndpoint = false;
      await t.enterText(find.byType(TextFormField), 'nuevo.example.org:8443');
      await t.pressLabel('Probar y guardar');
      expect(d.log('saveEndpoint'), hasLength(2));
      expect(t.enabled, isTrue);
      expect(d.log('setRemote'), isEmpty);
      expect(
        find.text('Conexión cifrada  ·  nuevo.example.org:8443'),
        findsOneWidget,
      );
      expect(find.text('Última IP local · 192.168.0.77'), findsOneWidget);
      await t.pressLabel('Ruta alternativa');
      expect(t.enabled, isFalse);
      expect(find.text('https://nuevo.example.org:8443'), findsOneWidget);
      expect(d.log('clearEndpoint'), isEmpty);
    },
  );

  testWidgets(
    'Al cancelar un cambio se conserva el servidor activo y su origen',
    (t) async {
      final d = _Routes()
        ..enabled = true
        ..away = true;
      await d.start(t);
      await t.pressLabel('Dirección remota');
      await t.enterText(find.byType(TextFormField), 'otra.example.org');
      await t.pressLabel('Cancelar');
      expect(d.log('saveEndpoint'), isEmpty);
      expect(d.log('clearEndpoint'), isEmpty);
      expect(find.text(d.endpoint), findsOneWidget);
      expect(
        find.text('Conexión cifrada  ·  casa.example.org'),
        findsOneWidget,
      );
      expect(t.enabled, isTrue);
    },
  );

  testWidgets(
    'Quitar necesita confirmación, conserva la IP y revoca la ruta al finalizar',
    (t) async {
      final d = _Routes()
        ..enabled = true
        ..away = true
        ..failClear = true;
      await d.start(t);
      await t.pressLabel('Dirección remota');
      await t.pressLabel('Quitar dirección');
      await t.pressLabel('Conservar');
      expect(d.log('clearEndpoint'), isEmpty);
      expect(d.enabled, isTrue);
      await t.pressLabel('Quitar dirección');
      await t.pressLabel('Quitar');
      expect(find.text('No se pudo borrar.'), findsOneWidget);
      expect(d.endpoint, 'https://casa.example.org');
      expect(d.enabled, isTrue);
      d.failClear = false;
      await t.pressLabel('Quitar dirección');
      await t.pressLabel('Quitar');
      expect(d.log('clearEndpoint'), hasLength(2));
      expect(d.log('clearEndpoint').last.arguments, isNull);
      expect(d.log('saveEndpoint'), isEmpty);
      expect(t.enabled, isFalse);
      expect(find.text('Configurar dirección HTTPS'), findsOneWidget);
      expect(find.text('Última IP local · 192.168.0.77'), findsOneWidget);
      expect(find.text('L20 · Sin conexión'), findsOneWidget);
      expect(find.text('Probar ruta alternativa'), findsNothing);
    },
  );

  testWidgets(
    'Durante la verificación se bloquea cerrar el editor y enviar dos veces',
    (t) async {
      final d = _Routes()..pendingEndpoint = Completer<String>();
      await d.start(t);
      await t.pressLabel('Dirección remota');
      await t.enterText(find.byType(TextFormField), 'nuevo.example.org:8443');
      final save = find.text('Probar y guardar');
      final location = t.getCenter(save);
      await t.tapAt(location);
      await t.tapAt(location);
      await t.pump();
      await t.pump(const Duration(milliseconds: 150));
      expect(d.log('saveEndpoint'), hasLength(1));
      await t.binding.handlePopRoute();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(TextFormField), findsOneWidget);
      expect(
        t
            .widget<TextButton>(find.widgetWithText(TextButton, 'Cancelar'))
            .onPressed,
        isNull,
      );
      await t.tapAt(const Offset(15, 20));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(TextFormField), findsOneWidget);
      d.pendingEndpoint!.complete('https://nuevo.example.org:8443');
      await t.pumpAndSettle();
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('https://nuevo.example.org:8443'), findsOneWidget);
    },
  );

  testWidgets(
    'Sin perfil no hay opción, consulta remota ni verificación de red',
    (t) async {
      final d = _Routes()..profile = '';
      await d.start(t);
      expect(find.text('L20 · Sin vincular'), findsOneWidget);
      expect(find.text('Ruta alternativa'), findsNothing);
      expect(find.text('Dirección remota'), findsNothing);
      expect(find.text('Probar ruta alternativa'), findsNothing);
      expect(d.log('check'), isEmpty);
      expect(d.log('testRemote'), isEmpty);
    },
  );

  testWidgets('La prueba explícita conserva el modo local, con éxito o error', (
    t,
  ) async {
    final d = _Routes();
    await d.start(t);
    expect(t.enabled, isFalse);
    expect(d.log('testRemote'), isEmpty);
    expect(find.textContaining('No mueve el portón'), findsOneWidget);
    await t.pressLabel('Probar ruta alternativa');
    expect(
      find.textContaining('El L20 respondió por la ruta alternativa'),
      findsOneWidget,
    );
    expect(d.log('testRemote').single.arguments, isNull);
    expect(find.text('L20 · Local'), findsOneWidget);
    d.failRemote = true;
    await t.pressLabel('Probar ruta alternativa');
    expect(find.text('Servidor sin conexión.'), findsOneWidget);
    expect(
      find.textContaining('El L20 respondió por la ruta alternativa'),
      findsNothing,
    );
    expect(find.text('L20 · Local'), findsOneWidget);
    expect(d.log('setRemote'), isEmpty);
    expect(d.log('check'), hasLength(1));
  });

  testWidgets(
    'Prioridad local, cambio a móvil y regreso con nueva IP sin perder el perfil',
    (t) async {
      final d = _Routes();
      await d.start(t);
      await t.pressLabel('Ruta alternativa');
      expect(d.log('setRemote').single.arguments, {'enabled': true});
      expect(t.enabled, isTrue);
      expect(find.text('L20 · Local'), findsOneWidget);
      await t.pressLabel('Probar ruta alternativa');
      d.away = true;
      await t.native('network', true);
      expect(
        find.textContaining('El L20 respondió por la ruta alternativa'),
        findsNothing,
      );
      expect(find.text('L20 · Remoto'), findsOneWidget);
      expect(
        find.text('Conexión cifrada  ·  casa.example.org'),
        findsOneWidget,
      );
      expect(find.text('Última IP local · 192.168.0.77'), findsOneWidget);
      await t.pressLabel('Buscar en la red');
      expect(d.log('find'), hasLength(1));
      expect(find.text('L20 · Remoto'), findsOneWidget);
      d.away = false;
      d.lan = '192.168.0.31';
      await t.native('network', true);
      expect(find.text('L20 · Local'), findsOneWidget);
      expect(find.textContaining('192.168.0.31'), findsOneWidget);
      expect(d.log('check'), hasLength(4));
      expect(d.log('testRemote'), hasLength(1));
    },
  );

  testWidgets(
    'Los eventos de ruta conservan la IP editable y cancelar no cambia el estado',
    (t) async {
      final d = _Routes()..enabled = true;
      await d.start(t);
      expect(t.enabled, isTrue);
      await t.native('ip', '192.168.0.42');
      await t.native('ip', 'remote');
      expect(find.text('Última IP local · 192.168.0.42'), findsOneWidget);
      await t.pressLabel('Comprobar IP local');
      expect(find.text('192.168.0.42'), findsOneWidget);
      await t.pressLabel('Cancelar');
      expect(d.log('ipHint'), isEmpty);
      expect(find.text('L20 · Remoto'), findsOneWidget);
      await t.pressLabel('Comprobar IP local');
      await t.enterText(find.byType(TextFormField), '192.168.0.45');
      await t.pressLabel('Verificar');
      expect(d.log('ipHint').single.arguments, {'text': '192.168.0.45'});
      expect(find.text('L20 · Local'), findsOneWidget);
    },
  );

  testWidgets(
    'La desactivación fuera de casa vuelve a comprobar solo la red local',
    (t) async {
      final d = _Routes()
        ..enabled = true
        ..away = true;
      await d.start(t);
      expect(find.text('L20 · Remoto'), findsOneWidget);
      await t.pressLabel('Ruta alternativa');
      expect(t.enabled, isFalse);
      expect(find.text('L20 · Sin conexión'), findsOneWidget);
      expect(find.text('No se encontró el L20.'), findsOneWidget);
      d.away = false;
      await t.ensureVisible(find.byTooltip('Comprobar conexión'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Comprobar conexión'));
      await t.pumpAndSettle();
      expect(find.text('L20 · Local'), findsOneWidget);
      expect(d.log('check'), hasLength(3));
      expect(d.log('testRemote'), isEmpty);
    },
  );

  testWidgets(
    'Sin escritura de preferencias no cambia la ruta y al sustituir perfil se desactiva',
    (t) async {
      final d = _Routes()
        ..enabled = true
        ..failSave = true;
      await d.start(t);
      await t.pressLabel('Ruta alternativa');
      expect(t.enabled, isTrue);
      expect(
        find.text('No se pudo guardar la preferencia de conexión.'),
        findsOneWidget,
      );
      await t.pressLabel('Probar ruta alternativa');
      await t.pressLabel('Perfil del L20');
      await t.enterText(find.byType(TextFormField).first, 'demo2');
      await t.enterText(find.byType(TextFormField).last, 'abcdefgh12345678');
      await t.pressLabel('Guardar');
      expect(d.profile, 'demo2');
      await t.scrollUntilVisible(find.text('Ruta alternativa'), -220);
      await t.pumpAndSettle();
      expect(t.enabled, isFalse);
      expect(find.text('Configurar dirección HTTPS'), findsOneWidget);
      expect(
        find.textContaining('El L20 respondió por la ruta alternativa'),
        findsNothing,
      );
      expect(d.log('find'), hasLength(1));
    },
  );

  testWidgets(
    'Un cambio de red descarta una prueba en curso y evita llamadas duplicadas',
    (t) async {
      final d = _Routes()
        ..enabled = true
        ..probe = Completer<bool>();
      await d.start(t);
      await Scrollable.ensureVisible(
        t.element(find.text('Probar ruta alternativa')),
        alignment: .5,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Probar ruta alternativa'));
      await t.pump();
      await t.tap(find.text('Probar ruta alternativa'));
      await t.pump();
      d.away = true;
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        app.bridge.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('network', true),
        ),
        (_) {},
      );
      d.probe!.complete(true);
      await t.pumpAndSettle();
      expect(d.log('testRemote'), hasLength(1));
      expect(
        find.textContaining('El L20 respondió por la ruta alternativa'),
        findsNothing,
      );
      expect(find.text('L20 · Remoto'), findsOneWidget);
    },
  );

  testWidgets(
    'Estado remoto legible en una pantalla pequeña con fuente ampliada',
    (t) async {
      final d = _Routes()
        ..enabled = true
        ..away = true;
      await d.start(t, width: 320);
      t.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      await t.pressLabel('Probar ruta alternativa');
      expect(
        find.textContaining('El L20 respondió por la ruta alternativa'),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );
}
