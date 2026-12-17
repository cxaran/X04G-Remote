import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'surface.dart';

Future<T?> sheet<T>(
  BuildContext context,
  String title,
  List<Widget> Function(BuildContext ctx, StateSetter change) content,
) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
          child: StatefulBuilder(
            builder: (ctx, change) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: headline.copyWith(fontSize: 23)),
                gap,
                ...content(ctx, change),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

const choices = <String, IconData>{
  'Infrarrojo · IR': Icons.settings_remote_outlined,
  'Radio · Automática': Icons.sensors,
  'Radio · 433.92 MHz': Icons.radio_outlined,
  'Crear widget': Icons.widgets_outlined,
  'Editar botón': Icons.edit_outlined,
  'Mover al inicio': Icons.vertical_align_top_rounded,
  'Marcar favorito': Icons.star_border_rounded,
  'Quitar favorito': Icons.star_rounded,
  'Diseño del mando': Icons.tune_rounded,
  'Cambiar nombre': Icons.drive_file_rename_outline,
  'Botones y widgets': Icons.grid_view_rounded,
  'Compartir control cifrado': Icons.ios_share,
  'Exportar archivo': Icons.save_alt_rounded,
  'Automático': Icons.auto_awesome_outlined,
  'Televisión': Icons.tv,
  'Portón': Icons.garage_outlined,
  'Botonera': Icons.dialpad,
  'Infrarrojo del teléfono': Icons.phone_android,
  'Enviar IR con teléfono': Icons.phone_android,
  'Infrarrojo del L20': Icons.router_outlined,
  'Enviar IR con L20': Icons.router_outlined,
  'Preguntar al enviar': Icons.help_outline,
  'Abrir archivo local': Icons.folder_open,
  'Importar control o perfil': Icons.content_paste_rounded,
  'Respaldar biblioteca': Icons.inventory_2_outlined,
};
Future<int?> chooseOption(
  BuildContext context,
  String title,
  List<String> options, {
  String? selected,
}) => sheet<int>(
  context,
  title,
  (ctx, change) => [
    for (int i = 0; i < options.length; i++)
      Builder(
        builder: (_) {
          final name = options[i], remove = name.startsWith('Eliminar ');
          return ListTile(
            minTileHeight: 58,
            contentPadding: const EdgeInsets.symmetric(horizontal: 2),
            leading: Icon(
              remove ? Icons.delete_outline : choices[name] ?? Icons.sensors,
              color: remove ? danger : green,
            ),
            title: Text(
              name,
              style: strong.copyWith(
                fontSize: 15,
                color: remove ? danger : ink,
              ),
            ),
            trailing: name == selected
                ? const Icon(Icons.check_circle, color: green)
                : null,
            onTap: () => Navigator.pop(ctx, i),
          );
        },
      ),
  ],
);

Future<List<String>?> askForm(
  BuildContext context,
  String title,
  List<String> labels, {
  List<String> values = const [],
  int secret = -1,
  int multi = -1,
  String hint = '',
  String ok = 'Guardar',
  bool template = false,
}) {
  final fields = List.generate(
    labels.length,
    (i) => i < values.length ? values[i] : '',
  );
  final key = GlobalKey<FormState>();
  var visible = false, layout = layouts.first;
  final remove = ok == 'Eliminar';
  String? validate(int i, String v) {
    final name = labels[i];
    if (name == 'Nombre' && (v.trim().isEmpty || v.length > 60)) {
      return 'Escribe entre 1 y 60 caracteres.';
    }
    if (name.startsWith('Repeticiones') && !RegExp(r'^[1-6]$').hasMatch(v)) {
      return 'Elige un valor del 1 al 6.';
    }
    if (name.startsWith('Portadora') &&
        !((int.tryParse(v) ?? 0) >= 20000 && (int.tryParse(v) ?? 0) <= 60000)) {
      return 'Usa entre 20 000 y 60 000 Hz.';
    }
    if (name.startsWith('Contraseña de 12') && v.length < 12) {
      return 'Usa al menos 12 caracteres.';
    }
    if (name == 'Clave local' && utf8.encode(v).length != 16) {
      return 'La clave debe tener 16 bytes.';
    }
    if (name == 'ID del dispositivo' &&
        !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(v.trim())) {
      return 'Revisa el ID del L20.';
    }
    if (name == 'Dirección IPv4' &&
        (v.trim().split('.').length != 4 ||
            v
                .trim()
                .split('.')
                .any(
                  (s) =>
                      !RegExp(r'^[0-9]{1,3}$').hasMatch(s) ||
                      int.parse(s) > 255,
                ))) {
      return 'Escribe una dirección IPv4 válida.';
    }
    return null;
  }

  return sheet<List<String>>(
    context,
    title,
    (ctx, change) => [
      if (template) ...[
        OutlinedButton.icon(
          onPressed: () => Navigator.pop(ctx, <String>[]),
          icon: const Icon(Icons.library_books_outlined, size: 20),
          label: const Text('Buscar en el catálogo'),
        ),
        gap,
      ],
      if (hint.isNotEmpty) ...[
        Text(hint, style: small.copyWith(fontSize: 14)),
        gap,
      ],
      Form(
        key: key,
        child: Column(
          children: [
            for (int i = 0; i < labels.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 16, top: 4),
                child: TextFormField(
                  initialValue: fields[i],
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType:
                      labels[i].startsWith('Repeticiones') ||
                          labels[i].startsWith('Portadora')
                      ? TextInputType.number
                      : i == multi
                      ? TextInputType.multiline
                      : TextInputType.text,
                  obscureText: i == secret && !visible,
                  maxLines: i == multi ? 4 : 1,
                  textInputAction: i == multi
                      ? TextInputAction.newline
                      : i == labels.length - 1
                      ? TextInputAction.done
                      : TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: labels[i],
                    suffixIcon: i != secret
                        ? null
                        : IconButton(
                            tooltip: visible
                                ? 'Ocultar contraseña'
                                : 'Mostrar contraseña',
                            icon: Icon(
                              visible
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                            ),
                            onPressed: () => change(() => visible = !visible),
                          ),
                  ),
                  validator: (v) => validate(i, v ?? ''),
                  onChanged: (v) => fields[i] = v,
                ),
              ),
          ],
        ),
      ),
      if (template) ...[
        const Text('Diseño del mando', style: strong),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 2,
          children: [
            for (final name in layouts)
              ChoiceChip(
                selected: name == layout,
                label: Text(name),
                selectedColor: sea,
                avatar: Icon(choices[name], size: 18, color: green),
                onSelected: (_) => change(() => layout = name),
              ),
          ],
        ),
        gap,
      ],
      FilledButton(
        style: remove ? FilledButton.styleFrom(backgroundColor: danger) : null,
        onPressed: () {
          if (key.currentState!.validate()) {
            Navigator.pop(ctx, [...fields, if (template) layout]);
          }
        },
        child: Text(ok),
      ),
      if (ok != 'Listo')
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancelar'),
        ),
    ],
  );
}
