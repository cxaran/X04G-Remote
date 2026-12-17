import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'sheets.dart';
import 'surface.dart';

const localChannel = MethodChannel('mx.x04g/local');
String formatHz(int hz) =>
    '${hz ~/ 1000},${(hz % 1000).toString().padLeft(3, '0')} Hz';

/// This is a presentation of the same native policy the widget uses. Recheck
/// the actual hardware at dispatch, even when the preview was loaded earlier.
class IrPlan {
  const IrPlan(this.hz, this.kind, this.nearest);
  final int hz, nearest;
  final String kind;
  bool get unavailable => kind == 'UNSUPPORTED';
  bool get trial => kind == 'TRIAL';
  String get original => formatHz(hz);
  String get output => formatHz(nearest);
  String get summary => switch (kind) {
    'ADJUST' => 'Teléfono · $original → $output',
    'EXTENDED' => 'Ajuste ampliado · $original → $output',
    'TRIAL' => 'Perfil de $original. Puedes probar a $output.',
    'UNSUPPORTED' => '$original fuera del rango del teléfono.',
    'EXACT' => 'Teléfono · $original',
    _ => 'Perfil · $original',
  };
  String get hint => switch (kind) {
    'ADJUST' =>
      'Ajuste automático de $original a $output. Se conservará la frecuencia del perfil.',
    'EXTENDED' =>
      'El ajuste ampliado usará $output en lugar de $original. Comprueba la respuesta del equipo.',
    'TRIAL' =>
      'La tecla usa $original. Puedes probar una vez a $output sin cambiar el mando. Si funciona, activa Ajuste ampliado en Dispositivos.',
    'UNSUPPORTED' =>
      'La tecla usa $original, fuera del rango del teléfono. Prueba otra variante del catálogo o el L20.',
    _ => summary,
  };
}

Future<Map<int, IrPlan>> irPlans(Iterable<int> input) async {
  final values = input.toSet().toList();
  if (values.isEmpty || values.length > 128) return {};
  try {
    final result = await localChannel.invokeMapMethod<int, dynamic>('irPlan', {
      'hz': values,
    });
    if (result == null) return {};
    return {
      for (final hz in values)
        if (result[hz] is Map)
          hz: IrPlan(
            hz,
            result[hz]['kind'] as String,
            result[hz]['nearest'] as int,
          ),
    };
  } on Object {
    // A failed read of capabilities must never block the catalog or a save.
    return {};
  }
}

enum IrTarget { phone, l20 }

Future<IrTarget?> pickIr(
  BuildContext context,
  String title,
  IrPlan? plan, {
  required bool phone,
  required bool linked,
}) {
  return sheet<IrTarget>(
    context,
    title,
    (ctx, _) => [
      if (phone && plan != null && plan.kind != 'UNKNOWN') ...[
        Text(plan.hint, style: small.copyWith(fontSize: 14)),
        const SizedBox(height: 6),
      ],
      if (phone && plan?.unavailable != true)
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 2),
          minTileHeight: 58,
          leading: const Icon(Icons.phone_android, color: green),
          title: Text(
            plan != null && plan.trial
                ? 'Probar a ${plan.output}'
                : 'Enviar IR con teléfono',
            style: strong.copyWith(fontSize: 15),
          ),
          onTap: () => Navigator.pop(ctx, IrTarget.phone),
        ),
      if (linked)
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 2),
          minTileHeight: 58,
          leading: const Icon(Icons.router_outlined, color: green),
          title: Text(
            'Enviar IR con L20',
            style: strong.copyWith(fontSize: 15),
          ),
          onTap: () => Navigator.pop(ctx, IrTarget.l20),
        ),
      if (plan?.unavailable == true || plan?.trial == true)
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(!linked && plan!.unavailable ? 'Entendido' : 'Cancelar'),
        ),
    ],
  );
}
