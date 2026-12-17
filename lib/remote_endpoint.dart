import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'surface.dart';

/// Returns the saved HTTPS origin, an empty string on removal or null on cancel.
Future<String?> editRemoteEndpoint(
  BuildContext context, {
  required MethodChannel channel,
  required String initial,
  required bool fromToggle,
}) => showModalBottomSheet<String>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  isDismissible: false,
  enableDrag: false,
  showDragHandle: false,
  builder: (_) => _EndpointEditor(channel, initial, fromToggle),
);

class _EndpointEditor extends StatefulWidget {
  const _EndpointEditor(this.channel, this.initial, this.fromToggle);
  final MethodChannel channel;
  final String initial;
  final bool fromToggle;

  @override
  State<_EndpointEditor> createState() => _EndpointEditorState();
}

class _EndpointEditorState extends State<_EndpointEditor> {
  late final input = TextEditingController(text: widget.initial);
  bool waiting = false;
  String? error;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> remove() async {
    if (waiting || widget.initial.isEmpty) return;
    FocusScope.of(context).unfocus();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('¿Quitar la dirección remota?'),
        content: const Text(
          'Se desactivará la ruta alternativa para la app y los widgets. '
          'Se conservarán el perfil y la IP local del L20.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Conservar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: danger),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) await submit(clear: true);
  }

  Future<void> submit({bool clear = false}) async {
    if (waiting) return;
    final value = input.text.trim();
    if (!clear && value.isEmpty) {
      setState(() => error = 'Escribe el dominio de tu servidor.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      waiting = true;
      error = null;
    });
    try {
      String result;
      if (clear) {
        final ok = await widget.channel.invokeMethod<bool>('clearEndpoint');
        if (ok != true) throw const FormatException();
        result = '';
      } else {
        // Android normalizes and verifies the endpoint before committing it.
        final origin = await widget.channel.invokeMethod<String>(
          'saveEndpoint',
          {'text': value},
        );
        if (origin == null || origin.isEmpty) throw const FormatException();
        result = origin;
      }
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (!mounted) return;
      final message = e is PlatformException ? e.message : null;
      setState(() {
        error =
            message ??
            (clear
                ? 'No se pudo quitar la dirección remota.'
                : 'No se pudo verificar el L20. Revisa la dirección e inténtalo de nuevo.');
        waiting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !waiting,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Dirección remota', style: headline.copyWith(fontSize: 23)),
              const SizedBox(height: 8),
              Text(
                widget.fromToggle
                    ? 'Primero verifica tu servidor. Después podrás activar la ruta alternativa.'
                    : 'Solo se guardará si el L20 responde. La prueba consulta el estado sin mover el portón.',
                style: small.copyWith(fontSize: 14),
              ),
              gap,
              TextFormField(
                controller: input,
                enabled: !waiting,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Servidor HTTPS',
                  hintText: 'https://casa.example.org',
                  prefixIcon: Icon(Icons.lock_outline_rounded),
                ),
                onFieldSubmitted: (_) => submit(),
                onChanged: (_) {
                  if (error != null) setState(() => error = null);
                },
              ),
              const SizedBox(height: 8),
              const Text(
                'Puedes escribir el dominio con o sin https://, incluir el puerto o pegar la dirección que termina en /v1/l20.',
                style: small,
              ),
              if (error != null) ...[
                const SizedBox(height: 10),
                Semantics(
                  liveRegion: true,
                  child: Text(error!, style: small.copyWith(color: danger)),
                ),
              ],
              gap,
              FilledButton(
                onPressed: waiting ? null : () => submit(),
                child: waiting
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Probar y guardar'),
              ),
              if (widget.initial.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: danger),
                  onPressed: waiting ? null : remove,
                  child: const Text('Quitar dirección'),
                ),
              TextButton(
                onPressed: waiting ? null : () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
