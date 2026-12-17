import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'catalog_data.dart';
import 'catalog_preview.dart';
import 'surface.dart';

class CatalogPage extends StatefulWidget {
  const CatalogPage({
    super.key,
    required this.repository,
    required this.save,
    required this.test,
    required this.canTest,
    this.phone = false,
    required this.savedNames,
  });
  final CatalogRepository repository;
  final Future<void> Function(Obj) save;
  final Future<void> Function(Obj) test;
  final bool canTest, phone;
  final List<String> savedNames;
  @override
  State<CatalogPage> createState() => CatalogPageState();
}

const _order = [
  'Televisión',
  'Aire acondicionado',
  'Ventilador',
  'Audio',
  'Barra de sonido',
  'Iluminación',
  'Persianas y cortinas',
  'Enchufes e interruptores',
  'Timbre',
  'Proyector',
  'Decodificador',
  'Reproductor',
  'Climatización',
  'Consola',
  'Otros',
];

class FamilyIcon extends StatelessWidget {
  const FamilyIcon(this.family, {super.key, this.size = 44});
  final String family;
  final double size;
  @override
  Widget build(BuildContext context) {
    final art = switch (family) {
      'Televisión' => Product.tv,
      'Aire acondicionado' || 'Climatización' => Product.air,
      'Audio' || 'Barra de sonido' => Product.speaker,
      'Ventilador' => Product.fan,
      _ => null,
    };
    if (art != null) return ProductArt(art, size: size);
    final icon = switch (family) {
      'Iluminación' => Icons.lightbulb_outline_rounded,
      'Timbre' => Icons.notifications_none_rounded,
      'Enchufes e interruptores' => Icons.power_outlined,
      'Persianas y cortinas' => Icons.blinds_outlined,
      'Consola' => Icons.sports_esports_outlined,
      'Reproductor' => Icons.play_circle_outline_rounded,
      'Decodificador' => Icons.dvr_rounded,
      'Proyector' => Icons.videocam_outlined,
      _ => Icons.settings_remote_rounded,
    };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: family == 'Iluminación' ? const Color(0xffffead1) : sea,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(icon, color: ink, size: size * .59),
    );
  }
}

class CatalogPageState extends State<CatalogPage> {
  List<CatalogItem>? items;
  // Index once per catalog session so typing never re-sorts the whole library.
  final byFamily = <bool, Map<String, List<CatalogItem>>>{false: {}, true: {}};
  final brandLists = <(bool, String), List<String>>{};
  int radios = 0;
  void prepare(List<CatalogItem> rows) {
    for (final item in rows) {
      (byFamily[item.rf]![item.category] ??= []).add(item);
      if (item.rf) radios++;
    }
  }

  bool failed = false, rf = false;
  String category = '', brand = '', query = '';
  final field = TextEditingController(), scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    field.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> load({bool retry = false}) async {
    if (retry) setState(() => failed = false);
    try {
      final data = await widget.repository.index(reset: retry);
      if (mounted) {
        prepare(data);
        setState(() => items = data);
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  void filter(VoidCallback f, {bool dismiss = true}) {
    if (dismiss) FocusScope.of(context).unfocus();
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(f);
  }

  void reset() {
    field.clear();
    category = brand = query = '';
  }

  bool stepBack() {
    if (query.isNotEmpty) {
      filter(() {
        field.clear();
        query = '';
      });
    } else if (brand.isNotEmpty) {
      filter(() => brand = '');
    } else if (category.isNotEmpty) {
      filter(reset);
    } else {
      return false;
    }
    return true;
  }

  Future<void> open(CatalogItem item) async {
    FocusScope.of(context).unfocus();
    final remote = await Navigator.of(context).push<Obj>(
      MaterialPageRoute(
        builder: (_) => CatalogPreview(
          item: item,
          repository: widget.repository,
          canTest: widget.canTest,
          phone: widget.phone,
          test: widget.test,
          savedNames: widget.savedNames,
        ),
      ),
    );
    if (remote != null && mounted) await widget.save(remote);
  }

  Future<void> pick(
    String title,
    List<String> options,
    String selected,
    void Function(String) select,
  ) async {
    FocusScope.of(context).unfocus();
    String search = '';
    final result = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: FractionallySizedBox(
            heightFactor: .84,
            child: StatefulBuilder(
              builder: (ctx, change) {
                final names = [
                  if (search.isEmpty) '',
                  ...options.where(
                    (v) => foldCatalog(v).contains(foldCatalog(search)),
                  ),
                ];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: Text(
                        title,
                        style: headline.copyWith(fontSize: 22),
                      ),
                    ),
                    if (options.length > 10)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                        child: TextField(
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: 'Filtrar lista',
                          ),
                          onChanged: (s) => change(() => search = s),
                        ),
                      ),
                    Expanded(
                      child: names.isEmpty
                          ? const Center(
                              child: Text('Sin coincidencias', style: small),
                            )
                          : ListView.builder(
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              itemCount: names.length,
                              itemBuilder: (context, i) => ListTile(
                                title: Text(
                                  names[i].isEmpty ? 'Todas' : names[i],
                                  style: strong,
                                ),
                                trailing: names[i] == selected
                                    ? const Icon(
                                        Icons.check_rounded,
                                        color: green,
                                      )
                                    : null,
                                onTap: () => Navigator.pop(ctx, names[i]),
                              ),
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    if (mounted && result != null) filter(() => select(result));
  }

  Widget modeButton(bool radio, int total) {
    final selected = rf == radio;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? ink : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => filter(() {
              if (rf != radio) {
                rf = radio;
                reset();
              }
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        radio ? Icons.sensors : Icons.settings_remote_rounded,
                        color: selected ? mint : green,
                        size: 20,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          radio ? 'Radio RF' : 'Infrarrojo',
                          textAlign: TextAlign.center,
                          style: strong.copyWith(
                            color: selected ? Colors.white : ink,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    catalogCount(total, radio),
                    style: small.copyWith(
                      color: selected ? mint : muted,
                      fontSize: 12,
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

  Widget filterButton(String text, VoidCallback tap) => Expanded(
    child: OutlinedButton(
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        side: const BorderSide(color: line),
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      onPressed: tap,
      child: Row(
        children: [
          Expanded(
            child: Text(text, overflow: TextOverflow.ellipsis, maxLines: 1),
          ),
          const Icon(Icons.expand_more_rounded, size: 20),
        ],
      ),
    ),
  );

  Future<void> info() async {
    FocusScope.of(context).unfocus();
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          appBar: AppBar(
            title: const Text('Acerca del catálogo', style: strong),
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  children: [
                    const Text('Cómo funciona', style: headline),
                    gap,
                    const Text('Infrarrojo', style: strong),
                    const Text(
                      'Busca tu marca o el modelo del mando. Prueba una tecla con el teléfono o el L20 y guarda las que quieras. Algunos modelos comparten perfil. El L20 usa su propia portadora. Los perfiles de Broadlink usan 38 kHz nominales.',
                      style: small,
                    ),
                    gap,
                    const Text('Radio RF', style: strong),
                    const Text(
                      'Una plantilla trae los nombres de las teclas. Una referencia sugiere funciones según el tipo de equipo. Aprende las señales de tu mando con el L20. La frecuencia y el sistema de codificación deben ser compatibles.',
                      style: small,
                    ),
                    gap,
                    const Text('En tu dispositivo', style: strong),
                    const Text(
                      'La búsqueda funciona sin Internet. El catálogo se actualiza con la aplicación. Tus controles y la configuración del L20 se guardan por separado.',
                      style: small,
                    ),
                    gap,
                    FutureBuilder<String>(
                      future: rootBundle.loadString('catalog/notices.md'),
                      builder: (_, s) => SelectableText(
                        s.data ?? 'Cargando fuentes…',
                        style: small,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (failed) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('No se pudo abrir el catálogo local.', style: strong),
            gap,
            const Text(
              'Comprueba el espacio libre. Tus mandos guardados siguen disponibles.',
              style: small,
            ),
            gap,
            FilledButton(
              onPressed: () => load(retry: true),
              child: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }
    if (items == null) return const Center(child: CircularProgressIndicator());
    final groups = byFamily[rf]!;
    final types = [
      ..._order.where(groups.containsKey),
      ...groups.keys.where((k) => !_order.contains(k)),
    ];
    final categories = {for (final k in types) k: groups[k]!.length};
    final scoped = category.isEmpty
        ? types.expand((k) => groups[k]!)
        : groups[category]!;
    final brands = brandLists[(rf, category)] ??=
        (scoped.map((e) => e.brand).toSet().toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())));
    final words = query
        .split(RegExp(r'\s+'))
        .map(foldCatalog)
        .where((s) => s.isNotEmpty)
        .toList();
    final browsing = category.isEmpty && brand.isEmpty && query.trim().isEmpty;
    final results = browsing
        ? <CatalogItem>[]
        : scoped
              .where(
                (e) =>
                    (brand == '' || e.brand == brand) &&
                    (words.isEmpty || words.every(e.searchText.contains)),
              )
              .toList();
    return CustomScrollView(
      controller: scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
          sliver: SliverList.list(
            children: [
              Row(
                children: [
                  const Expanded(child: Text('Catálogo', style: headline)),
                  IconButton(
                    tooltip: 'Fuentes y ayuda',
                    onPressed: info,
                    icon: const Icon(Icons.info_outline_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    children: [
                      modeButton(false, items!.length - radios),
                      modeButton(true, radios),
                    ],
                  ),
                ),
              ),
              gap,
              TextField(
                controller: field,
                textInputAction: TextInputAction.search,
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: 'Buscar marca o modelo',
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: Colors.white,
                  enabledBorder: const OutlineInputBorder(
                    borderSide: BorderSide(color: line),
                    borderRadius: BorderRadius.all(Radius.circular(16)),
                  ),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Borrar búsqueda',
                          icon: const Icon(Icons.close),
                          onPressed: () => filter(() {
                            field.clear();
                            query = '';
                          }),
                        ),
                ),
                onChanged: (v) => filter(() => query = v, dismiss: false),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  filterButton(
                    category == '' ? 'Categoría' : category,
                    () => pick('Categoría', types, category, (v) {
                      category = v;
                      brand = '';
                    }),
                  ),
                  const SizedBox(width: 10),
                  filterButton(
                    brand == '' ? 'Marca' : brand,
                    () => pick('Marca', brands, brand, (v) => brand = v),
                  ),
                ],
              ),
              if (rf && browsing)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'Elige una plantilla y aprende las teclas de tu mando con el L20.',
                    style: small,
                  ),
                ),
              if (browsing)
                const Padding(
                  padding: EdgeInsets.fromLTRB(2, 20, 0, 10),
                  child: Text('Por dispositivo', style: strong),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${catalogNumber(results.length)} ${results.length == 1 ? 'resultado' : 'resultados'}',
                        style: strong,
                      ),
                    ),
                    TextButton(
                      onPressed: () => filter(reset),
                      child: const Text('Limpiar filtros'),
                    ),
                  ],
                ),
            ],
          ),
        ),
        if (!browsing && results.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Icon(Icons.search_off_rounded, size: 40, color: muted),
                  gap,
                  const Text('Sin coincidencias', style: strong),
                  const Text(
                    'Prueba solo con la marca, busca el modelo del mando o quita los filtros.',
                    textAlign: TextAlign.center,
                    style: small,
                  ),
                  gap,
                  TextButton.icon(
                    onPressed: () => filter(() {
                      brand = category = '';
                      rf = !rf;
                    }),
                    icon: const Icon(Icons.swap_horiz_rounded),
                    label: Text(
                      rf ? 'Buscar en infrarrojo' : 'Buscar en radio RF',
                    ),
                  ),
                ],
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 32),
          sliver: SliverList.builder(
            itemCount: browsing ? types.length : results.length,
            itemBuilder: (context, i) {
              final last = i == (browsing ? types.length : results.length) - 1;
              final entry = browsing ? null : results[i];
              final type = entry?.category ?? types[i];
              const r = Radius.circular(20);
              return Material(
                color: Colors.white,
                clipBehavior: Clip.antiAlias,
                borderRadius: BorderRadius.vertical(
                  top: i == 0 ? r : Radius.zero,
                  bottom: last ? r : Radius.zero,
                ),
                child: Column(
                  children: [
                    if (i > 0)
                      const Divider(
                        indent: 18,
                        endIndent: 18,
                        height: 1,
                        color: line,
                      ),
                    EntryRow(
                      FamilyIcon(type, size: browsing ? 46 : 40),
                      entry?.fullTitle ?? type,
                      entry == null
                          ? catalogCount(categories[type]!, rf)
                          : '${category == '' ? '$type · ' : ''}${entry.subtitle}',
                      entry == null
                          ? () => filter(() => category = type)
                          : () => open(entry),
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
}
