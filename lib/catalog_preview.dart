import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'catalog_data.dart';
import 'sheets.dart';
import 'surface.dart';
import 'ir_compat.dart';

class CatalogPreview extends StatefulWidget {
  const CatalogPreview({
    super.key,
    required this.item,
    required this.repository,
    required this.test,
    required this.canTest,
    this.phone = false,
    required this.savedNames,
  });
  final CatalogItem item;
  final CatalogRepository repository;
  final Future<void> Function(Obj) test;
  final bool canTest, phone;
  final List<String> savedNames;
  @override
  State<CatalogPreview> createState() => _Preview();
}

class _Preview extends State<CatalogPreview> {
  CatalogItem get item => widget.item;
  List<CatalogKey>? labels;
  Map<int, IrPlan> plans = {};
  late Set<int> frequencies;
  String get carrierText {
    if (frequencies.length == 1) {
      final hz = frequencies.single;
      return plans[hz]?.summary ?? 'Perfil · ${formatHz(hz)}';
    }
    if (plans.values.any((p) => p.unavailable)) {
      return 'Algunas teclas están fuera del rango del teléfono.';
    }
    if (plans.values.any((p) => p.trial)) {
      return 'Hay frecuencias cercanas que puedes probar.';
    }
    return '${frequencies.length} frecuencias · Consulta cada tecla';
  }

  final selected = <int>{};
  bool failed = false, saving = false, onlySelected = false;
  final query = TextEditingController();
  String term = '';
  int? testing;
  final scroll = ScrollController();
  bool get locked => testing != null || saving;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    scroll.dispose();
    query.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final keys = await widget.repository.keys(item);
      if (!mounted) return;
      frequencies = item.rf ? <int>{} : keys.map((k) => k.hz).toSet();
      if (widget.phone && !item.rf) plans = await irPlans(frequencies);
      if (!mounted) return;
      setState(() {
        labels = keys;
        // Keep the most common actions at hand, including a small set of
        // climate modes. Hundreds of optional presets remain searchable.
        selected.addAll(
          List.generate(keys.length > 100 ? 12 : keys.length, (i) => i),
        );
      });
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  void message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void toggle(int index) {
    if (locked) return;
    if (!selected.contains(index) && selected.length == 100) {
      message('Puedes elegir hasta 100 teclas. Quita alguna para añadir otra.');
      return;
    }
    setState(() {
      if (!selected.remove(index)) selected.add(index);
      if (selected.isEmpty) onlySelected = false;
    });
  }

  Future<void> test(int i) async {
    if (locked || item.rf) return;
    if (!widget.canTest) {
      message(
        'Vincula el L20 en Dispositivos o usa un teléfono con emisor IR. Puedes guardar el mando ahora.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => testing = i);
    try {
      final b = (await widget.repository.selected(item, labels!, [i])).single;
      if (mounted) await widget.test(b);
    } catch (_) {
      message('No se pudo preparar la señal.');
    } finally {
      if (mounted) setState(() => testing = null);
    }
  }

  Future<void> save() async {
    if (locked || selected.isEmpty) return;
    FocusScope.of(context).unfocus();
    final ordered = selected.toList()..sort();
    String proposed = item.suggestedName;
    int number = 1;
    while (widget.savedNames.any((n) => plain(n) == plain(proposed))) {
      proposed = '${shortText(item.suggestedName, 52)} (${++number})';
    }
    final result = await askForm(
      context,
      item.rf ? 'Guardar plantilla' : 'Guardar control',
      ['Nombre'],
      values: [proposed],
      hint: item.rf ? 'Las teclas quedan listas para aprender con el L20.' : 'Las teclas elegidas se guardarán en Mis controles. Puedes editarlas después.',
    );
    if (!mounted || result == null) return;
    setState(() => saving = true);
    try {
      final keys = labels!;
      final buttons = item.rf
          ? <Obj>[]
          : await widget.repository.selected(item, keys, ordered);
      final remote = <String, dynamic>{
        'name': label(result.first),
        'layout': item.tv ? 'Televisión' : 'Botonera',
        if (item.rf) 'slots': [for (final i in ordered) keys[i].name],
        'buttons': buttons,
      };
      if (item.rf) rfSlots(remote);
      if (mounted) Navigator.pop(context, remote);
    } catch (_) {
      message(
        'No se pudo leer la selección. Revisa las teclas y vuelve a intentarlo.',
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget summary() {
    final text = item.reference
        ? 'Esta ficha identifica el equipo. Elige las funciones que tenga tu mando y apréndelas después con el L20.'
        : item.rf
        ? 'Aprende cada tecla con tu mando original y el L20. Esta plantilla guarda los nombres de las funciones.'
        : widget.canTest
        ? 'Pulsa Probar y elige el emisor para comprobar una tecla antes de guardar.'
        : 'Puedes guardar las teclas ahora. Para probarlas necesitas vincular el L20 o usar el emisor IR del teléfono.';
    return Material(
      color: ink,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  item.rf ? Icons.sensors : Icons.settings_remote_rounded,
                  size: 18,
                  color: mint,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '${item.category}  ·  ${item.origin}',
                    style: small.copyWith(
                      color: mint,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              item.fullTitle,
              style: headline.copyWith(fontSize: 22, color: Colors.white),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            if (item.fullTitle.length > 66)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: mint),
                onPressed: () => sheet<void>(
                  context,
                  'Modelos y variantes',
                  (ctx, change) => [
                    SelectableText(item.fullTitle, style: small),
                  ],
                ),
                child: const Text('Ver nombres completos'),
              ),
            const SizedBox(height: 8),
            Text(text, style: small.copyWith(color: const Color(0xffd0e2e9))),
            if (!item.rf) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.graphic_eq_rounded, color: mint, size: 19),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      carrierText,
                      style: small.copyWith(
                        color: mint,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget keyList() {
    final keys = labels!;
    final parts = term
        .split(RegExp(r'\s+'))
        .map(foldCatalog)
        .where((s) => s.isNotEmpty)
        .toList();
    final visible = [
      for (int i = 0; i < keys.length; i++)
        if ((!onlySelected || selected.contains(i)) &&
            (parts.isEmpty || parts.every(keys[i].searchText.contains)))
          i,
    ];
    final all = visible.isNotEmpty && visible.every(selected.contains);
    return CustomScrollView(
      controller: scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          sliver: SliverList.list(
            children: [
              summary(),
              gap,
              if (keys.length > 10)
                TextField(
                  controller: query,
                  onChanged: (v) => setState(() => term = v),
                  autocorrect: false,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: Colors.white,
                    hintText:
                        keys.length > 100 &&
                            item.category == 'Aire acondicionado'
                        ? 'Ej. Frío 24 auto'
                        : 'Buscar tecla',
                    suffixIcon: term == ''
                        ? null
                        : IconButton(
                            tooltip: 'Borrar filtro',
                            onPressed: () {
                              query.clear();
                              setState(() => term = '');
                            },
                            icon: const Icon(Icons.close),
                          ),
                  ),
                ),
              if (keys.length > 100) ...[
                const SizedBox(height: 8),
                Text(
                  '${catalogNumber(keys.length)} funciones disponibles. Elige hasta 100 para este mando.',
                  style: small,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    FilterChip(
                      label: const Text('Elegidas'),
                      selected: onlySelected,
                      onSelected: selected.isEmpty
                          ? null
                          : (v) => setState(() => onlySelected = v),
                    ),
                    TextButton(
                      onPressed: selected.isEmpty
                          ? null
                          : () => setState(() {
                              selected.clear();
                              onlySelected = false;
                            }),
                      child: const Text('Quitar todas'),
                    ),
                  ],
                ),
              ],
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${selected.length} de ${catalogNumber(keys.length)} ${keys.length == 1 ? 'tecla' : 'teclas'}',
                      style: strong.copyWith(fontSize: 14),
                    ),
                  ),
                  if (visible.isNotEmpty &&
                      !onlySelected &&
                      (all || selected.union(visible.toSet()).length <= 100))
                    TextButton(
                      onPressed: locked
                          ? null
                          : () => setState(() {
                              if (all) {
                                selected.removeAll(visible);
                              } else {
                                selected.addAll(visible);
                              }
                            }),
                      child: Text(all ? 'Desmarcar' : 'Elegir todas'),
                    ),
                ],
              ),
              if (visible.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(18),
                  child: Text(
                    'Ninguna tecla coincide con tu búsqueda.',
                    style: small,
                  ),
                ),
            ],
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 20),
          sliver: SliverList.builder(
            itemCount: visible.length,
            itemBuilder: (ctx, pos) {
              final i = visible[pos],
                  key = keys[i],
                  isOn = selected.contains(i);
              const r = Radius.circular(18);
              return Material(
                color: Colors.white,
                clipBehavior: Clip.antiAlias,
                borderRadius: BorderRadius.vertical(
                  top: pos == 0 ? r : Radius.zero,
                  bottom: pos == visible.length - 1 ? r : Radius.zero,
                ),
                child: Column(
                  children: [
                    if (pos != 0)
                      const Divider(
                        color: line,
                        indent: 14,
                        endIndent: 14,
                        height: 1,
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: locked ? null : () => toggle(i),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Row(
                                children: [
                                  Checkbox(
                                    value: isOn,
                                    onChanged: locked ? null : (_) => toggle(i),
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          key.name,
                                          style: strong.copyWith(
                                            fontSize: 15,
                                            color: isOn ? ink : muted,
                                          ),
                                        ),
                                        if (!item.rf && frequencies.length > 1)
                                          Text(
                                            plans[key.hz]?.summary ??
                                                formatHz(key.hz),
                                            style: small,
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (!item.rf)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: TextButton(
                              onPressed: locked ? null : () => test(i),
                              child: testing == i
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text('Probar'),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !locked,
    child: Scaffold(
      appBar: AppBar(
        actions: [
          if (item.count > 10)
            IconButton(
              tooltip: 'Volver al buscador',
              icon: const Icon(Icons.manage_search_rounded),
              onPressed: () {
                if (scroll.hasClients) {
                  scroll.animateTo(
                    0,
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOut,
                  );
                }
              },
            ),
        ],
        title: Text(
          item.rf
              ? (item.reference ? 'Referencia RF' : 'Plantilla RF')
              : 'Control infrarrojo',
          style: strong,
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: failed
                ? const Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'No se pudo abrir esta ficha. Vuelve al catálogo para elegir otra.',
                      style: strong,
                    ),
                  )
                : labels == null
                ? const CircularProgressIndicator()
                : keyList(),
          ),
        ),
      ),
      bottomNavigationBar: labels == null
          ? null
          : Material(
              color: Colors.white,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                  child: Align(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 584),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: locked || selected.isEmpty ? null : save,
                          icon: const Icon(Icons.add_rounded),
                          label: Text(
                            saving
                                ? 'Guardando…'
                                : item.rf
                                ? 'Guardar plantilla'
                                : 'Guardar control',
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
    ),
  );
}
