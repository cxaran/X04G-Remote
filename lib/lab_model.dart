import 'dart:convert';

class LabProfile {
  final int mask;
  final String name;
  const LabProfile(this.mask, this.name);

  bool get screen => (mask & 1) != 0;
  bool get audio => (mask & 2) != 0;
  bool get nfc => (mask & 4) != 0;
  String get tag => 'P$mask';
  String get description => mask == 0
      ? 'Pantalla quieta, sin tono ni solicitud de lectura NFC. Úsalo como referencia.'
      : [
          if (screen) 'Movimiento suave en pantalla',
          if (audio) 'Tono bajo de 440 Hz',
          if (nfc) 'Modo lector NFC-A',
        ].join('  ·  ');
}

const labProfiles = [
  LabProfile(0, 'Reposo'),
  LabProfile(1, 'Pantalla'),
  LabProfile(2, 'Audio'),
  LabProfile(3, 'Pantalla + audio'),
  LabProfile(4, 'NFC'),
  LabProfile(5, 'NFC + pantalla'),
  LabProfile(6, 'NFC + audio'),
  LabProfile(7, 'Los tres'),
];

enum Observation {
  unknown('Sin anotar'),
  still('Sin movimiento'),
  moved('Vi movimiento'),
  unseen('No lo observé');

  final String label;
  const Observation(this.label);
}

enum LabResult {
  manual(
    'Solo teléfono',
    'No se utilizó un receptor. Aquí puedes anotar tu observación.',
  ),
  none(
    'Sin captura',
    'El L20 respondió y no devolvió una trama válida. Puede haber emisiones que no reconozca.',
  ),
  capture(
    'Trama con dato de 433.92 MHz',
    'El L20 devolvió una trama con ese dato. Podría ser una captura previa o de otro equipo.',
  ),
  other(
    'Frecuencia diferente',
    'La frecuencia indicada por el L20 no coincide con la solicitada.',
  ),
  unspecified(
    'Trama sin frecuencia',
    'El L20 devolvió una trama sin una frecuencia concreta. Origen desconocido.',
  ),
  unconfirmed(
    'Escucha sin confirmar',
    'El L20 no confirmó la solicitud ni devolvió una trama. Revisa la conexión y repite la prueba.',
  );

  final String label, description;
  const LabResult(this.label, this.description);
}

class TrialRow {
  final LabProfile profile;
  final LabResult result;
  final int ms;
  final DateTime when;
  Observation observation;
  TrialRow(
    this.profile,
    this.result,
    this.ms,
    this.when, [
    this.observation = Observation.unknown,
  ]);

  static TrialRow fromResponse(
    LabProfile profile,
    bool listen,
    Map<dynamic, dynamic>? response,
  ) {
    final result = LabResult.values.byName(response!['status'] as String);
    final ms = response['ms'] as int;
    if (ms < 0 || ms > 5000 || listen == (result == LabResult.manual)) {
      throw const FormatException('Respuesta no válida.');
    }
    return TrialRow(profile, result, ms, DateTime.now());
  }

  List<Object> values() => [
    profile.mask,
    result.name,
    ms,
    when.millisecondsSinceEpoch,
    observation.name,
  ];
  static const limit = 80;
  static List<TrialRow> read(String value) {
    final rows = <TrialRow>[];
    try {
      for (final data in (jsonDecode(value) as List).take(limit)) {
        try {
          final duration = data[2] as int;
          if (duration < 0 || duration > 5000) continue;
          rows.add(
            TrialRow(
              labProfiles[data[0] as int],
              LabResult.values.byName(data[1]),
              duration,
              DateTime.fromMillisecondsSinceEpoch(data[3]),
              Observation.values.byName(data[4]),
            ),
          );
        } catch (_) {
          continue;
        }
      }
    } catch (_) {
      return [];
    }
    return rows;
  }

  String get date {
    String two(int i) => i.toString().padLeft(2, '0');
    return '${two(when.day)}/${two(when.month)}/${when.year}  ${two(when.hour)}:${two(when.minute)}:${two(when.second)}';
  }

  String get duration => '${(ms / 1000).toStringAsFixed(2)} s';
  static String report(List<TrialRow> rows) => [
    'X04G 0.6 · Laboratorio RF · ${rows.length} pruebas',
    'L20 opcional en escucha a 433.92 MHz. Sin envío de códigos de mando.',
    'Las capturas y el movimiento observado no identifican al emisor.',
    for (final row in rows)
      '${row.date} · ${row.profile.tag} ${row.profile.name} · ${row.duration} · ${row.result.label} · ${row.observation.label}',
  ].join('\n');
}
