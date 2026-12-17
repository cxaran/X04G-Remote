import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'lab_model.dart';
import 'surface.dart';

const lab = MethodChannel('mx.x04g/lab');

/// Standalone test surface. The channel never receives a remote or a key.
class RfLab extends StatefulWidget {
  const RfLab({super.key});
  @override
  State<RfLab> createState() => _RfLabState();
}

class _RfLabState extends State<RfLab>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final AnimationController wave = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );
  LabProfile selected = labProfiles.first;
  bool busy = false,
      started = false,
      cancelling = false,
      listen = false,
      linked = false,
      history = false;
  String nfc = 'loading';
  String? error;
  final rows = <TrialRow>[];
  TrialRow? reviewing;
  bool get nfcBlocked => selected.nfc && nfc != 'ready';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    lab.setMethodCallHandler((call) async {
      if (mounted &&
          call.method == 'started' &&
          call.arguments == selected.mask &&
          busy &&
          !cancelling) {
        setState(() => started = true);
        if (selected.screen) wave.repeat();
      }
    });
    info(first: true);
  }

  Future<void> info({bool first = false}) async {
    try {
      final data = await lab.invokeMapMethod<String, dynamic>('info');
      if (!mounted || data == null) return;
      setState(() {
        nfc = data['nfc'] as String;
        linked = data['linked'] == true;
        if (!linked) listen = false;
        if (first) rows.addAll(TrialRow.read(data['history'] ?? '[]'));
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          nfc = 'error';
          error = 'No se pudo consultar el teléfono. Vuelve a abrir el laboratorio.';
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      info();
    } else if (busy) {
      stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    lab.setMethodCallHandler(null);
    if (busy) lab.invokeMethod<void>('stop');
    wave.dispose();
    super.dispose();
  }

  Future<void> stop() async {
    if (!busy || cancelling) return;
    setState(() => cancelling = true);
    wave.stop();
    try {
      await lab.invokeMethod<void>('stop');
    } catch (_) {
      /* Native cutoff is independent. */
    }
  }

  Future<void> persist() async {
    try {
      await lab.invokeMethod<void>('record', {
        'history': jsonEncode(rows.map((r) => r.values()).toList()),
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo guardar el historial local.'),
          ),
        );
      }
    }
  }

  Future<void> run() async {
    if (busy ||
        nfcBlocked ||
        nfc == 'loading' ||
        nfc == 'error' ||
        reviewing != null ||
        history) {
      return;
    }
    setState(() {
      busy = true;
      started = false;
      cancelling = false;
      error = null;
    });
    try {
      final data = await lab.invokeMapMethod<String, dynamic>('start', {
        'mask': selected.mask,
        'listen': listen,
      });
      if (!mounted || cancelling) return;
      final row = TrialRow.fromResponse(selected, listen, data);
      rows.insert(0, row);
      if (rows.length > TrialRow.limit) rows.removeLast();
      reviewing = row;
      persist();
    } on PlatformException catch (e) {
      if (!cancelling && e.code != 'cancelled') {
        error = e.message ?? 'No se pudo completar la prueba.';
      }
    } catch (_) {
      if (!cancelling) error = 'La prueba no produjo un resultado válido.';
    } finally {
      if (mounted) {
        wave.stop();
        setState(() {
          busy = false;
          started = false;
          cancelling = false;
        });
        info();
      }
    }
  }

  Future<void> copy() async {
    if (rows.isEmpty) return;
    try {
      await Clipboard.setData(ClipboardData(text: TrialRow.report(rows)));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Informe copiado sin claves ni señales.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo copiar el informe.')),
        );
      }
    }
  }

  Future<void> clear() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Borrar el historial de pruebas?'),
        content: const Text('Tus mandos y widgets se conservarán.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    setState(rows.clear);
    await persist();
  }

  void goBack() {
    if (busy) {
      stop();
      return;
    }
    if (reviewing != null) {
      setState(() => reviewing = null);
      return;
    }
    if (history) {
      setState(() => history = false);
      return;
    }
    Navigator.pop(context);
  }

  Widget panel(LabProfile profile, {bool testing = false}) {
    final unavailable = profile.nfc && nfc != 'ready';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ink,
        borderRadius: BorderRadius.circular(25),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.science_outlined, color: mint, size: 19),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'EXPERIMENTAL   ·   ${profile.tag}',
                    style: small.copyWith(
                      fontSize: 12,
                      color: mint,
                      fontWeight: FontWeight.w800,
                      letterSpacing: .65,
                    ),
                  ),
                ),
                if (!testing)
                  const Text(
                    '5 s',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              profile.name,
              style: headline.copyWith(color: Colors.white, fontSize: 26),
            ),
            const SizedBox(height: 5),
            Text(
              unavailable
                  ? (nfc == 'off'
                        ? 'Activa NFC en Ajustes para usar este perfil.'
                        : 'Este teléfono no ofrece lectura NFC.')
                  : profile.description,
              style: small.copyWith(
                color: const Color(0xffcbe1e5),
                fontSize: 14,
              ),
            ),
            if (testing) ...[
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                height: 112,
                child: CustomPaint(painter: _Wave(wave)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget profileTile(LabProfile p) {
    final on = selected == p;
    final missing = p.nfc && nfc != 'ready';
    final unavailable = missing && nfc == 'missing';
    final color = unavailable
        ? muted
        : on
        ? green
        : ink;
    return Semantics(
      selected: on,
      button: true,
      child: Material(
        color: on ? sea : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: on ? green : line, width: on ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() {
            selected = p;
            error = null;
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                Text(
                  p.tag,
                  style: small.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    p.name,
                    style: strong.copyWith(
                      fontSize: 14,
                      height: 1.2,
                      color: color,
                    ),
                  ),
                ),
                if (on || missing) ...[
                  const SizedBox(width: 4),
                  Icon(
                    on ? Icons.check_circle_rounded : Icons.block_rounded,
                    size: 16,
                    color: color,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget options() {
    return ListView(
      key: const PageStorageKey('settings'),
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
      children: [
        panel(selected),
        const SizedBox(height: 12),
        Text(
          'Compara el teléfono con el reposo. Ningún perfil envía el código del portón ni confirma una emisión de 433.92 MHz.',
          style: small.copyWith(color: ink),
        ),
        gap,
        Row(
          children: [
            const Expanded(child: Text('Perfiles', style: strong)),
            Text(switch (nfc) {
              'ready' => 'NFC activo',
              'off' => 'NFC apagado',
              'missing' => 'Sin NFC',
              'loading' => 'Consultando…',
              _ => 'NFC sin verificar',
            }, style: small),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            final columns =
                box.maxWidth < 310 ||
                    MediaQuery.textScalerOf(context).scale(14) > 18
                ? 1
                : 2;
            return Column(
              children: [
                for (int i = 0; i < 8; i += columns)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: profileTile(labProfiles[i])),
                          if (columns == 2) ...[
                            const SizedBox(width: 8),
                            Expanded(child: profileTile(labProfiles[i + 1])),
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 5),
        Group([
          SwitchListTile(
            value: listen,
            onChanged: !linked
                ? null
                : (v) => setState(() {
                    listen = v;
                    error = null;
                  }),
            title: const Text('Escuchar con el L20', style: strong),
            subtitle: Text(
              !linked
                  ? 'Opcional. Vincúlalo en Dispositivos.'
                  : listen
                  ? 'Solo recepción local a 433.92 MHz. Se descartan los códigos.'
                  : 'Apagado. La prueba usa solo el teléfono.',
              style: small,
            ),
            contentPadding: const EdgeInsets.fromLTRB(15, 4, 10, 4),
          ),
        ]),
        if (error != null) ...[
          gap,
          Semantics(
            liveRegion: true,
            child: Text(
              error!,
              style: strong.copyWith(fontSize: 14, color: danger),
            ),
          ),
        ],
        const SizedBox(height: 12),
        const Text(
          'Mantén la zona despejada. Para comparar, deja el móvil en la misma posición y evita pulsar otros mandos.',
          style: small,
        ),
      ],
    );
  }

  Widget testing() => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      panel(selected, testing: true),
      gap,
      Semantics(
        liveRegion: true,
        child: Text(
          cancelling
              ? 'Deteniendo…'
              : !started
              ? (listen ? 'Localizando el L20…' : 'Preparando…')
              : 'Prueba en curso · hasta 5 s',
          style: strong,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        listen
            ? 'Escucha solicitada al L20. La prueba termina con la primera trama válida o al cumplirse el plazo.'
            : 'Solo teléfono. Observa el entorno sin tocar el mando.',
        style: small,
      ),
      gap,
      OutlinedButton.icon(
        onPressed: cancelling ? null : stop,
        icon: const Icon(Icons.stop_rounded),
        label: const Text('Detener prueba'),
      ),
    ],
  );
  Widget result(TrialRow row) => ListView(
    key: const ValueKey('result'),
    padding: const EdgeInsets.all(18),
    children: [
      Text('${row.profile.tag}  ·  ${row.profile.name}', style: headline),
      const SizedBox(height: 6),
      Text('${row.date}    ·    ${row.duration}', style: small),
      gap,
      Group([
        EntryRow(
          Icon(
            row.result == LabResult.manual
                ? Icons.phone_android_rounded
                : Icons.sensors_rounded,
            color: green,
          ),
          row.result.label,
          row.result.description,
          null,
        ),
      ]),
      const SizedBox(height: 24),
      const Text('¿Qué observaste en el portón?', style: strong),
      const SizedBox(height: 12),
      Group([
        for (final o in Observation.values.skip(1))
          EntryRow(
            Icon(
              row.observation == o
                  ? Icons.radio_button_checked
                  : Icons.radio_button_off,
              color: green,
            ),
            o.label,
            '',
            () {
              setState(() => row.observation = o);
              persist();
            },
            trailing: const SizedBox.shrink(),
          ),
      ]),
      gap,
      Text(
        row.observation == Observation.moved
            ? 'Mantén despejada la zona. La coincidencia no demuestra que el teléfono haya movido el portón. Evita repetir la prueba si hay movimiento.'
            : 'Solo se guarda el resultado de la prueba y tu observación en este teléfono.',
        style: small,
      ),
      gap,
      FilledButton(
        onPressed: goBack,
        child: Text(history ? 'Volver al historial' : 'Volver a los perfiles'),
      ),
      if (!history)
        TextButton(
          onPressed: () => setState(() {
            history = true;
            reviewing = null;
          }),
          child: const Text('Ver historial'),
        ),
    ],
  );
  Widget records() => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      if (rows.isEmpty) ...[
        const Text('No hay pruebas guardadas.', style: strong),
        gap,
        const Text(
          'Aquí podrás comparar los perfiles y copiar el informe.',
          style: small,
        ),
      ] else ...[
        FilledButton.icon(
          onPressed: copy,
          icon: const Icon(Icons.copy_rounded),
          label: const Text('Copiar informe'),
        ),
        gap,
        const Text(
          'Solo en este teléfono · Últimas 80 pruebas. Toca una fila para cambiar tu observación.',
          style: small,
        ),
        gap,
        Group([
          for (final r in rows)
            EntryRow(
              Text(r.profile.tag, style: strong.copyWith(color: green)),
              r.profile.name,
              '${r.date} · ${r.duration}\n${r.result.label} · ${r.observation.label}',
              () => setState(() => reviewing = r),
            ),
        ]),
        gap,
        TextButton(
          onPressed: clear,
          child: const Text(
            'Borrar historial',
            style: TextStyle(color: danger),
          ),
        ),
      ],
    ],
  );
  @override
  Widget build(BuildContext context) {
    final setup = !busy && !history && reviewing == null;
    return PopScope(
      canPop: setup,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) goBack();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: goBack),
          titleSpacing: 0,
          title: Text(
            reviewing != null
                ? 'Resultado'
                : history
                ? 'Historial RF'
                : 'Laboratorio RF',
            style: strong.copyWith(fontSize: 20),
          ),
          actions: [
            if (setup)
              IconButton(
                tooltip: 'Historial de pruebas',
                onPressed: () => setState(() => history = true),
                icon: const Icon(Icons.history_rounded),
              ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  Expanded(
                    child: busy
                        ? testing()
                        : reviewing != null
                        ? result(reviewing!)
                        : history
                        ? records()
                        : options(),
                  ),
                  if (setup)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed:
                              nfcBlocked || nfc == 'loading' || nfc == 'error'
                              ? null
                              : run,
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: Text(
                            nfcBlocked
                                ? 'NFC no disponible'
                                : 'Probar ${selected.tag} · 5 s',
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Wave extends CustomPainter {
  _Wave(this.phase) : super(repaint: phase);
  final Animation<double> phase;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = mint
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (double x = 4; x < size.width - 2; x += 8) {
      final d =
          (.24 + .16 * math.sin(2 * math.pi * (x / size.width + phase.value))) *
          size.height;
      canvas.drawLine(
        Offset(x, size.height / 2 - d),
        Offset(x, size.height / 2 + d),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_Wave old) => old.phase != phase;
}
