import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

typedef Obj = Map<String, dynamic>;
Never invalid() =>
    throw const FormatException('Señal o formato no compatible.');
String label(dynamic s) =>
    s is String && s.trim().isNotEmpty && s.length <= 60 ? s.trim() : invalid();
List<int> pulses(String code) {
  final b = base64Decode(code);
  if (b.length < 12 || b.length > 8192 || b.length.isOdd) invalid();
  final data = ByteData.sublistView(b);
  final p = [
    for (int i = 0; i < b.length; i += 2) data.getUint16(i, Endian.little),
  ];
  if (p.any((v) => v < 20) || p.reduce((a, b) => a + b) > 2000000) invalid();
  return p;
}

Obj button(String name, bool rf, String code, {int hz = 38000, int times = 1}) {
  if (code.length > 32768 ||
      code.isEmpty ||
      times < 1 ||
      times > 6 ||
      hz < 20000 ||
      hz > 60000) {
    invalid();
  }
  if (rf) {
    final d = jsonDecode(utf8.decode(base64Decode(code)));
    if (d is! Obj ||
        !['2', 2].contains(d['ver']) ||
        d['num'] != 1 ||
        d['data0'] is! String ||
        base64Decode(d['data0']).isEmpty ||
        !['[0]', '[1]'].contains(jsonEncode(d['lv'])) ||
        d.keys.any(
          (k) => RegExp(r'^data[0-9]+$').hasMatch(k) && k != 'data0',
        )) {
      invalid();
    }
    for (final k in ['study_feq', 'feq']) {
      if (d.containsKey(k)) {
        final f = double.tryParse(d[k].toString());
        if (f == null || !f.isFinite || (f != 0 && (f < 250 || f > 1000))) {
          invalid();
        }
      }
    }
  } else {
    if (code.startsWith('1') && code.length % 4 == 1) code = code.substring(1);
    pulses(code);
  }
  return {
    'name': label(name),
    'rf': rf,
    'code': code,
    'hz': hz,
    'times': times,
  };
}

/// Suggested RF keys are labels only. Codes and widget IDs belong exclusively
/// to buttons that have actually been learned.
List<String> rfSlots(Obj remote) {
  final values = remote['slots'];
  if (values == null) return const [];
  if (values is! List || values.length > 50) invalid();
  final names = values.map(label).toList();
  if (names.map(plain).toSet().length != names.length) invalid();
  return names;
}

Obj parseRemote(dynamic d) {
  if (d is! Obj) invalid();
  if (d.containsKey('data0') || d.containsKey('code') && d['buttons'] == null) {
    final code = d.containsKey('data0')
        ? base64Encode(utf8.encode(jsonEncode(d)))
        : d['code'];
    return {
      'name': 'Mando RF',
      'buttons': [button('Accionar', true, code)],
    };
  }
  if (d['version'] != 1 || d['buttons'] is! List || d['buttons'].length > 100) {
    invalid();
  }
  return {
    'name': label(d['name']),
    if (layouts.contains(d['layout'])) 'layout': d['layout'],
    if (d['slots'] != null) 'slots': rfSlots(d),
    if (d['gateVersion'] == 1) 'gateVersion': 1,
    'buttons': [
      for (final b in d['buttons'])
        button(
          b['name'],
          b['rf'],
          b['code'],
          times: b['times'] ?? 1,
          hz: b['hz'] ?? 38000,
        ),
    ],
  };
}

Obj remoteData(Obj r) => {
  'version': 1,
  'name': r['name'],
  if (layouts.contains(r['layout'])) 'layout': r['layout'],
  if (r['slots'] != null) 'slots': rfSlots(r),
  if (r['gateVersion'] == 1) 'gateVersion': 1,
  'buttons': [
    for (final Obj b in r['buttons'])
      {...b}
        ..remove('fav')
        ..remove('id'),
  ],
};
Obj backupData(List<Obj> lib) => {
  'version': 1,
  'kind': 'library',
  'controls': lib.map(remoteData).toList(),
};
List<Obj> readBackup(Obj raw) {
  if (raw['version'] != 1 ||
      raw['kind'] != 'library' ||
      raw['controls'] is! List) {
    invalid();
  }
  return (raw['controls'] as List).map(parseRemote).toList();
}

const layouts = ['Automático', 'Portón', 'Televisión', 'Botonera'];
final _random = Random.secure();
String _newId() =>
    base64Url.encode(List.generate(18, (_) => _random.nextInt(256)));
String plain(String s) {
  var t = s.toLowerCase().trim();
  for (final pair in ['áa', 'ée', 'íi', 'óo', 'úu']) {
    t = t.replaceAll(pair[0], pair[1]);
  }
  return t;
}

bool gateName(Obj r) =>
    RegExp(r'\b(porton|garaje|garage|cochera)\b').hasMatch(plain(r['name']));
String displayType(Obj r) {
  if (layouts.contains(r['layout']) && r['layout'] != 'Automático') {
    return r['layout'];
  }
  if (rfSlots(r).isNotEmpty) return 'Botonera';
  if (gateName(r)) return 'Portón';
  if (RegExp(r'\b(tv|tele|television|televisor|roku|smarttv|proyector)\b')
      .hasMatch(plain(r['name']))) {
    return 'Televisión';
  }
  return (r['buttons'] as List).any((b) => !b['rf'])
      ? 'Televisión'
      : 'Botonera';
}

/// Only migrate the former one-button gate preset. Never override later edits.
bool prepareLibrary(List<Obj> remotes) {
  final seen = <String>{};
  var changed = false;
  for (final r in remotes) {
    final bs = (r['buttons'] as List).cast<Obj>();
    if (r['gateVersion'] != 1 &&
        bs.length == 1 &&
        bs.first['rf'] == true &&
        (gateName(r) || r['layout'] == 'Portón') &&
        plain(bs.first['name']) == 'accionar') {
      if (bs.first['times'] == 1) bs.first['times'] = 4;
      r['gateVersion'] = 1;
      changed = true;
    }
    for (final b in bs) {
      if (b['id'] is! String ||
          !RegExp(r'^[a-zA-Z0-9_-]{24}$').hasMatch(b['id']) ||
          !seen.add(b['id'])) {
        b['id'] = _newId();
        seen.add(b['id']);
        changed = true;
      }
    }
  }
  return changed;
}
