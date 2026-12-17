import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remote/home_wifi.dart';
import 'package:remote/ir_compat.dart';
import 'package:remote/surface.dart';

class FakeNetworks {
  List<String> names = [];
  int rechecks = 0;
  bool allowed = true, fail = false;
  final calls = <String>[];
  Future<Object?> handle(MethodCall call) async {
    calls.add(call.method);
    switch (call.method) {
      case 'homeNetworks':
        return names;
      case 'allowWifi':
      case 'wifiPermission':
        return allowed;
      case 'currentWifi':
        if (!allowed) {
          throw PlatformException(code: 'permission', message: 'Falta permiso');
        }
        return 'Sala';
      case 'saveHomeNetworks':
        if (fail) throw PlatformException(code: 'io');
        return names = (call.arguments['names'] as List).cast<String>();
      default:
        throw StateError('Unexpected method ${call.method}');
    }
  }

  Future<void> start(WidgetTester t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 650);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      localChannel,
      handle,
    );
    await t.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: Scaffold(
          body: HomeWifiPicker(
            disabled: false,
            onChanged: () async {
              rechecks++;
            },
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tapOption(find.text('Redes WiFi de casa'));
  }
}

extension on WidgetTester {
  Future<void> tapOption(Finder finder) async {
    await ensureVisible(finder);
    await pumpAndSettle();
    await tap(finder);
    await pumpAndSettle();
  }
}

void main() {
  testWidgets('Añade el WiFi actual y una segunda banda, sin emitir', (
    t,
  ) async {
    final f = FakeNetworks();
    await f.start(t);
    expect(f.calls, ['homeNetworks']);
    await t.tapOption(find.text('Añadir WiFi actual'));
    expect(find.text('Red actual'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Sala 5 GHz');
    await t.tapOption(find.text('Guardar redes'));
    expect(f.names, ['Sala', 'Sala 5 GHz']);
    expect(f.rechecks, 1);
    expect(f.calls.where((s) => s == 'allowWifi'), isEmpty);
    expect(find.text('Sala  ·  Sala 5 GHz'), findsOneWidget);
  });
  testWidgets('Quitar y cancelar no modifican la lista guardada', (t) async {
    final f = FakeNetworks()..names = ['Casa'];
    await f.start(t);
    await t.tapOption(find.byTooltip('Quitar Casa'));
    await t.tapOption(find.text('Cancelar'));
    expect(f.names, ['Casa']);
    expect(f.rechecks, 0);
    await t.tapOption(find.text('Redes WiFi de casa'));
    await t.tapOption(find.byTooltip('Quitar Casa'));
    await t.tapOption(find.text('Guardar redes'));
    expect(f.names, isEmpty);
    expect(f.calls, isNot(contains('allowWifi')));
    expect(f.rechecks, 1);
  });
  testWidgets('Un nombre manual se conserva si Android oculta el SSID', (
    t,
  ) async {
    final f = FakeNetworks()..allowed = false;
    await f.start(t);
    await t.enterText(find.byType(TextField), 'Red de prueba');
    await t.tapOption(find.text('Guardar redes'));
    expect(f.names, ['Red de prueba']);
    expect(f.calls.where((s) => s == 'allowWifi'), hasLength(1));
    expect(find.textContaining('Falta permiso de ubicación'), findsOneWidget);
  });
  testWidgets('Red duplicada, UTF-8 excesivo y permiso denegado no guardan', (
    t,
  ) async {
    final f = FakeNetworks()
      ..names = ['Red']
      ..allowed = false;
    await f.start(t);
    await t.tapOption(find.text('Añadir WiFi actual'));
    expect(find.text('Falta permiso'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Red');
    await t.tapOption(find.byTooltip('Añadir red'));
    expect(find.textContaining('ya está'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'á' * 17);
    await t.tapOption(find.text('Guardar redes'));
    expect(find.textContaining('32 bytes'), findsOneWidget);
    expect(f.calls, isNot(contains('saveHomeNetworks')));
    expect(f.rechecks, 0);
  });
  testWidgets('Fallo al guardar deja corregir sin perder la red nueva', (
    t,
  ) async {
    final f = FakeNetworks()..fail = true;
    await f.start(t);
    await t.enterText(find.byType(TextField), 'Nueva');
    await t.tapOption(find.text('Guardar redes'));
    expect(find.textContaining('No se pudo guardar'), findsOneWidget);
    expect(f.names, isEmpty);
    expect(f.rechecks, 0);
    f.fail = false;
    await t.tapOption(find.text('Guardar redes'));
    expect(f.names, ['Nueva']);
    expect(f.rechecks, 1);
  });
}
