import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ir_compat.dart' show localChannel;
import 'surface.dart';

class HomeWifiPicker extends StatefulWidget {
  const HomeWifiPicker({
    super.key,
    required this.disabled,
    required this.onChanged,
  });
  final bool disabled;
  final Future<void> Function() onChanged;
  @override
  State<HomeWifiPicker> createState() => _Picker();
}

class _Picker extends State<HomeWifiPicker> {
  List<String> names = [];
  bool loading = true, failed = false, permitted = true;
  Future<bool> canRead() async {
    try {
      return await localChannel.invokeMethod<bool>('wifiPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    read();
  }

  Future<void> read() async {
    try {
      names = await localChannel.invokeListMethod<String>('homeNetworks') ?? [];
      permitted = names.isEmpty || await canRead();
      failed = false;
    } on MissingPluginException {
      names = [];
    } catch (_) {
      failed = true;
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> open() async {
    if (failed) {
      setState(() => loading = true);
      await read();
      if (!mounted || failed) return;
    }
    final result = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      useSafeArea: true,
      builder: (_) => _Networks(names),
    );
    if (!mounted || result == null) return;
    final allowed = result.isEmpty || await canRead();
    if (!mounted) return;
    setState(() {
      names = result;
      permitted = allowed;
    });
    await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final caption = loading
        ? 'Cargando…'
        : failed
        ? 'Toca para volver a cargar'
        : names.isEmpty
        ? 'Automático · comprobar el L20 en cualquier WiFi'
        : names.length <= 2
        ? names.join('  ·  ')
        : '${names.length} redes  ·  ${names.take(2).join(', ')}…';
    return EntryRow(
      const Icon(Icons.wifi_rounded, color: green),
      'Redes WiFi de casa',
      permitted ? caption : '$caption · Falta permiso de ubicación precisa',
      widget.disabled || loading ? null : open,
    );
  }
}

class _Networks extends StatefulWidget {
  const _Networks(this.names);
  final List<String> names;
  @override
  State<_Networks> createState() => _NetworksState();
}

class _NetworksState extends State<_Networks> {
  late final List<String> names = List.of(widget.names);
  final input = TextEditingController();
  bool busy = false, requested = false;
  String? error;
  String? current;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void add(String raw) {
    final v = raw;
    if (v.trim().isEmpty ||
        utf8.encode(v).length > 32 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(v)) {
      setState(
        () => error = 'Escribe el nombre exacto de la red, de 1 a 32 bytes.',
      );
    } else if (names.contains(v)) {
      setState(() => error = 'Esta red ya está en la lista.');
    } else if (names.length >= 32) {
      setState(() => error = 'Puedes guardar hasta 32 redes.');
    } else {
      setState(() {
        names.add(v);
        input.clear();
        error = null;
      });
      FocusScope.of(context).unfocus();
    }
  }

  Future<void> detect() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      requested = true;
      final ssid = await localChannel.invokeMethod<String>('currentWifi');
      if (!mounted) return;
      if (ssid == null || ssid.isEmpty) {
        setState(
          () => error = 'Android no mostró la red. Puedes escribir su nombre.',
        );
      } else {
        current = ssid;
        if (!names.contains(ssid)) {
          add(ssid);
        }
      }
    } on PlatformException catch (e) {
      if (mounted) {
        setState(
          () => error = e.message ?? 'Puedes escribir el nombre de la red.',
        );
      }
    } catch (_) {
      if (mounted) setState(() => error = 'No se pudo leer la red WiFi.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (busy) return;
    if (input.text.isNotEmpty) {
      add(input.text);
      if (input.text.isNotEmpty) return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (names.isNotEmpty && !requested) {
        requested = true;
        try {
          await localChannel.invokeMethod<bool>('allowWifi');
        } on PlatformException {
          // Keep the list even if this version of Android hides the SSID.
        } on MissingPluginException {
          /* Manual entry also works in the absence of the WiFi API. */
        }
        if (!mounted) return;
      }
      final saved = await localChannel.invokeListMethod<String>(
        'saveHomeNetworks',
        {'names': names},
      );
      if (saved == null) throw const FormatException();
      if (mounted) Navigator.of(context).pop(saved);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'No se pudo guardar la lista. Vuelve a intentarlo.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          18,
          20,
          18 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Redes WiFi de casa', style: headline.copyWith(fontSize: 23)),
            const SizedBox(height: 8),
            const Text(
              'En estas redes se busca primero el L20 local. En otras redes identificadas y con datos móviles se usa la ruta alternativa si está activa.',
              style: small,
            ),
            gap,
            if (names.isNotEmpty) ...[
              for (final name in names)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.wifi_rounded, color: green),
                  title: Text(name, style: strong),
                  subtitle: name == current
                      ? const Text('Red actual', style: small)
                      : null,
                  trailing: IconButton(
                    tooltip: 'Quitar $name',
                    icon: const Icon(
                      Icons.remove_circle_outline_rounded,
                      color: danger,
                    ),
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            names.remove(name);
                            error = null;
                          }),
                  ),
                ),
              const Divider(color: line),
            ],
            OutlinedButton.icon(
              icon: const Icon(Icons.add_rounded),
              onPressed: busy ? null : detect,
              label: const Text('Añadir WiFi actual'),
            ),
            const SizedBox(height: 8),
            const Text(
              'Al añadir o guardar redes, Android puede pedir ubicación precisa para leer el nombre del WiFi. La lista se guarda solo en este teléfono.',
              style: small,
            ),
            gap,
            TextField(
              controller: input,
              enabled: !busy,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              onSubmitted: add,
              onChanged: (_) {
                if (error != null) setState(() => error = null);
              },
              decoration: InputDecoration(
                labelText: 'Nombre de la red (SSID)',
                hintText: 'Ej. Casa 5 GHz',
                suffixIcon: IconButton(
                  tooltip: 'Añadir red',
                  onPressed: busy ? null : () => add(input.text),
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (error != null)
              Text(
                error!,
                style: small.copyWith(
                  color: danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (error == null)
              const Text(
                'Si la lista está vacía o Android oculta el nombre, primero se comprueba el L20 por WiFi.',
                style: small,
              ),
            gap,
            FilledButton(
              onPressed: busy ? null : save,
              child: Text(busy ? 'Espera…' : 'Guardar redes'),
            ),
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      ),
    ),
  );
}
