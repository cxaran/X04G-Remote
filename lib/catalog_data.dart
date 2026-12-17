import 'dart:convert';
import 'dart:io' show zlib;

import 'package:flutter/services.dart';

import 'model.dart';

const catalogChannel = MethodChannel('mx.x04g/catalog');
final _separator = RegExp(r'[^a-z0-9\u0400-\u04ff\u3000-\u9fff]+');
String foldCatalog(String value) =>
    plain(value)
        .replaceAll('ñ', 'n')
        .replaceAll('ü', 'u')
        .replaceAll(_separator, '');
String shortText(String s, int length) {
  if (s.length <= length) return s;
  final high = s.codeUnitAt(length - 1);
  return s
      .substring(0, high >= 0xd800 && high <= 0xdbff ? length - 1 : length)
      .trim();
}

String catalogNumber(int n) =>
    n < 1000 ? '$n' : '${n ~/ 1000},${(n % 1000).toString().padLeft(3, "0")}';
String catalogCount(int n, bool radio) =>
    '${catalogNumber(n)} ${radio ? (n == 1 ? 'ficha' : 'fichas') : (n == 1 ? 'perfil' : 'perfiles')}';

class CatalogItem {
  CatalogItem(List row)
    : id = row[0],
      kind = row[1],
      brand = row[2],
      model = row[3],
      category = row[4],
      origin = row[5],
      count = row[6];
  final int id, count;
  final String kind, brand, model, category, origin;
  bool get rf => kind != 'ir';
  bool get reference => kind == 'reference';
  bool get tv => category == 'Televisión';
  int? variant;
  late final String title =
      model == 'Modelo sin especificar' || plain(brand) == plain(model)
      ? brand
      : model.length > brand.length &&
            model.toLowerCase().startsWith(brand.toLowerCase()) &&
            ' _-'.contains(model[brand.length])
      ? model
      : '$brand $model';
  String get fullTitle =>
      variant == null ? title : '$title · Variante $variant';
  String get suggestedName {
    final prefix = switch (category) {
      'Televisión' => 'TV',
      'Aire acondicionado' => 'Aire',
      'Ventilador' => 'Ventilador',
      'Persianas y cortinas' => 'Persiana',
      'Enchufes e interruptores' => 'Interruptor',
      'Iluminación' => 'Luz',
      'Timbre' => 'Timbre',
      'Audio' => 'Audio',
      _ => '',
    };
    return shortText(
      [
        if (prefix.isNotEmpty && !plain(title).startsWith('${plain(prefix)} '))
          prefix,
        title.split(', ').first,
        if (variant != null) 'v$variant',
      ].join(' '),
      60,
    );
  }

  String get subtitle => reference
      ? 'Referencia · $origin'
      : rf
      ? 'Plantilla · $count ${count == 1 ? 'tecla' : 'teclas'}'
      : '${catalogNumber(count)} ${count == 1 ? "tecla" : "teclas"} · $origin';
  late final String searchText = foldCatalog(
    '$title $category ${tv ? "tv" : ""} ${category == "Aire acondicionado" ? "minisplit clima" : ""} $origin',
  );
}

class CatalogKey {
  CatalogKey(List pair) : name = label(pair[0]), hz = pair[1];
  final String name;
  final int hz;
  late final searchText = foldCatalog(name);
}

class CatalogRepository {
  Future<List<CatalogItem>>? _index;
  Future<List<CatalogItem>> index({bool reset = false}) {
    if (reset) _index = null;
    return _index ??= _load();
  }

  Future<List<CatalogItem>> _load() async {
    final rows = await catalogChannel.invokeListMethod<dynamic>('index');
    if (rows == null || rows.isEmpty) invalid();
    final entries = rows.map((raw) => CatalogItem(raw as List)).toList();
    entries.sort((a, b) {
      final brand = a.brand.toLowerCase().compareTo(b.brand.toLowerCase());
      if (brand != 0) return brand;
      final model = a.model.toLowerCase().compareTo(b.model.toLowerCase());
      return model == 0 ? a.id.compareTo(b.id) : model;
    });
    final versions = <(String, String), List<CatalogItem>>{};
    for (final item in entries) {
      (versions[(item.category, item.title)] ??= []).add(item);
    }
    for (final variants in versions.values.where((v) => v.length > 1)) {
      for (final (i, item) in variants.indexed) {
        item.variant = i + 1;
      }
    }
    return entries;
  }

  Future<List<CatalogKey>> keys(CatalogItem item) async {
    final data = await catalogChannel.invokeMethod<String>('keys', {
      'id': item.id,
    });
    final keys = (jsonDecode(data!) as List).map((k) => CatalogKey(k)).toList();
    if (keys.length != item.count || keys.isEmpty) invalid();
    return keys;
  }

  // Each compressed block holds 48 signals. An unsaved remote remains in the
  // public database and only the requested buttons cross into the library.
  Future<List<Obj>> selected(
    CatalogItem item,
    List<CatalogKey> keys,
    List<int> indices,
  ) async {
    if (item.rf ||
        indices.isEmpty ||
        indices.length > 100 ||
        indices.toSet().length != indices.length) {
      invalid();
    }
    final parts = indices.map((i) => i ~/ 48).toSet().toList();
    final blobs = await catalogChannel.invokeMapMethod<int, Uint8List>(
      'blocks',
      {'id': item.id, 'parts': parts},
    );
    final blocks = <int, List>{
      for (final n in parts)
        n: jsonDecode(utf8.decode(zlib.decode(blobs![n]!))) as List,
    };
    return [
      for (final i in indices)
        button(keys[i].name, false, blocks[i ~/ 48]![i % 48], hz: keys[i].hz),
    ];
  }
}
