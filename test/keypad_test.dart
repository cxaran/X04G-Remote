import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remote/handset.dart';
import 'package:remote/model.dart';
import 'package:remote/surface.dart';

void main() {
  testWidgets(
    'Teclado de TV en 320 dp con búsqueda y selección sin envío al navegar',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 716);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final calls = <String>[];
      final keys = [
        'Encendido',
        'OK',
        for (var i = 0; i < 10; i++) '$i',
        'Guía',
        'Información',
        'Subtítulos',
      ];
      final Obj remote = {
        'name': 'TV demo',
        'layout': 'Televisión',
        'buttons': [
          for (final key in keys) <String, dynamic>{'name': key, 'rf': false},
        ],
      };
      await t.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                Handset(
                  remote: remote,
                  onTap: (b) => calls.add(b['name']),
                  onHold: (_) {},
                  onLearn: (_) {},
                  onWidget: () {},
                  onEdit: () {},
                  onSource: () {},
                  source: 'Elegir emisor IR',
                  sending: false,
                  connected: true,
                ),
              ],
            ),
          ),
        ),
      );
      await t.tap(find.text('Teclado'));
      await t.pumpAndSettle();
      expect(find.text('3'), findsOneWidget);
      expect(calls, isEmpty);
      await t.enterText(find.byType(TextField), 'subti');
      await t.pumpAndSettle();
      expect(find.text('3'), findsNothing);
      expect(calls, isEmpty);
      await t.tap(find.text('Subtítulos'));
      await t.pumpAndSettle();
      expect(calls, ['Subtítulos']);
      await t.tap(find.text('Mando'));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('OK'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
