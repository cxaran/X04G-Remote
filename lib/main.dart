import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'model.dart';
import 'handset.dart';
import 'catalog.dart';
import 'catalog_data.dart';
import 'surface.dart';
import 'sheets.dart';
import 'rf_lab.dart';
import 'ir_compat.dart';
import 'remote_endpoint.dart';
import 'home_wifi.dart';

import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks;

const bridge = localChannel;
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Manrope',
    ], await rootBundle.loadString('fonts/OFL.txt'));
  });
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'X04G Remote',
      locale: const Locale('es', 'MX'),
      supportedLocales: const [Locale('es', 'MX')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: appTheme(),
      home: const Home(),
    ),
  );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> with WidgetsBindingObserver {
  List<Obj> remotes = [];
  Obj? current;
  bool online = false,
      phone = false,
      busy = false,
      loaded = false,
      learning = false;
  String id = '', ip = '', status = '';
  int tab = 0;
  final catalog = CatalogRepository();
  final catalogKey = GlobalKey<CatalogPageState>();
  static const navTabs = [0, 3, 1, 2];

  bool editing = false, searching = false, listening = false, reviewing = false;
  String query = '';
  List<Obj> widgets = [];
  bool widgetError = false, widgetsLoaded = false;
  int widgetQuery = 0;
  final searchField = TextEditingController();

  String lastAction = '';
  bool sending = false,
      choosingEmitter = false,
      extendedIr = false,
      changingIr = false;
  Future<void> readStatus() async {
    try {
      final value = await bridge.invokeMethod('lastAction');
      if (value is String) update(() => lastAction = value);
    } catch (_) {}
  }

  String deviceName = '', carriers = '', snapshot = '[]';
  bool selectingFile = false, checking = false, failedLoad = false;
  bool remoteEnabled = false, viaRemote = false, changingRoute = false;
  String endpoint = '';
  bool testingRoute = false, recheckRoute = false;
  int routeRevision = 0;
  String? routeError, testError;
  bool testPassed = false;
  bool get routeBusy =>
      checking || changingRoute || testingRoute || busy || sending;

  String count(Obj r) =>
      buttons(r).length == 1 ? '1 botón' : '${buttons(r).length} botones';
  Iterable<Obj> buttons(Obj r) => (r['buttons'] as List).cast<Obj>();
  String librarySummary(Obj remote) {
    final names = rfSlots(remote).map(plain).toSet();
    final keys = buttons(remote);
    final learned = keys
        .where((key) => key['rf'] == true && names.contains(plain(key['name'])))
        .length;
    final tally = names.length == 1
        ? (learned == 0 ? '1 por aprender' : '1 aprendida')
        : '$learned de ${names.length} aprendidas';
    return [
      names.isEmpty ? count(remote) : tally,
      if (names.isNotEmpty && keys.isEmpty) 'Plantilla RF',
      ...keys.map((b) => b['rf'] == true ? 'RF' : 'IR').toSet(),
    ].join('   ·   ');
  }

  void update([VoidCallback? f]) {
    if (mounted) setState(f ?? () {});
  }

  void say(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
        );
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    bridge.setMethodCallHandler((c) async {
      if (c.method == 'ip' && !checking && !recheckRoute && id.isNotEmpty) {
        final value = c.arguments;
        if (value is String && value.isNotEmpty) {
          update(() => markRoute(value));
        }
      }
      if (c.method == 'ready' && learning) {
        update(() {
          listening = true;
          status = 'Pulsa ahora la tecla del mando junto al L20.';
        });
      }
      if (c.method == 'network' && loaded && id.isNotEmpty) {
        update(() {
          invalidateRoute();
          recheckRoute = true;
        });
        await refreshRouteIfNeeded();
      }
      if (c.method == 'wake') await wake();
    });
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    bridge.setMethodCallHandler(null);
    searchField.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        loaded &&
        !busy &&
        !selectingFile) {
      if (tab == 1) refreshWidgets();
      wake();
    }
    if (state == AppLifecycleState.paused && learning) {
      bridge.invokeMethod('cancel');
    }
  }

  Future<void> load() async {
    try {
      final data = await bridge.invokeListMethod<String>('load');
      if (data == null) return;
      if (data.first.isNotEmpty) {
        remotes = (jsonDecode(data.first) as List).cast<Obj>();
      }
      id = data[1];
      ip = data[2] == 'remote' ? '' : data[2];
      phone = data[3] == 'true';
      snapshot = jsonEncode(remotes);
      if (data.length > 4) deviceName = data[4];
      if (data.length > 5) carriers = data[5];
      extendedIr = data.length > 6 && data[6] == 'true';
      endpoint = id.isNotEmpty && data.length > 8 ? data[8] : '';
      remoteEnabled = endpoint.isNotEmpty && data[7] == 'true';
      if (prepareLibrary(remotes)) {
        await bridge.invokeMethod('save', {'text': jsonEncode(remotes)});
        snapshot = jsonEncode(remotes);
        await bridge.invokeMethod('widget', {'text': 'Elegir botón'});
      }
      failedLoad = false;
      loaded = true;
      update();
      await wake();
    } catch (_) {
      update(() => failedLoad = true);
      say('No se pudo abrir la biblioteca protegida.');
    }
  }

  Future<void> wake() async {
    if (!loaded ||
        busy ||
        sending ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    await readStatus();
    if (await bridge.invokeMethod<bool>('take') == true) {
      for (final r in remotes) {
        for (final b in buttons(r)) {
          if (b['fav'] == true) {
            update(() {
              tab = 0;
              editing = false;
              current = r;
            });
            // Legacy exported intents may only open the remote. Never send on launch.
            if (!gateName(r) && displayType(r) != 'Portón' && b['rf'] == true) {
              await send(b, requireChoice: true);
            }
            return;
          }
        }
      }
      say('Marca un botón con la estrella para usar el widget.');
    } else if (id.isNotEmpty && !routeBusy) {
      await check(false);
    }
  }

  Future<void> guarded(Future<void> Function() fn) async {
    if (busy) return;
    update(() {
      busy = true;
      status = 'Verificando el L20 en tu red…';
    });
    try {
      await fn();
    } on PlatformException catch (e) {
      say(e.message ?? 'Operación fallida.');
    } catch (_) {
      say('Formato incompatible o datos incompletos.');
    } finally {
      update(() {
        busy = false;
        learning = false;
        listening = false;
        reviewing = false;
      });
      await refreshRouteIfNeeded();
    }
  }

  // Keep the last verified LAN address even while the remote path is in use.
  void markRoute(String value) {
    if (value == 'remote' && !remoteEnabled) return;
    viaRemote = value == 'remote';
    if (!viaRemote) ip = value;
    online = true;
    routeError = null;
  }

  void invalidateRoute() {
    routeRevision++;
    online = false;
    viaRemote = false;
    routeError = null;
    testError = null;
    testPassed = false;
  }

  Future<void> refreshRouteIfNeeded() async {
    if (mounted && recheckRoute && !routeBusy && !selectingFile) {
      await check(false);
    }
  }

  Future<void> check(bool force) async {
    if (checking || id.isEmpty || !mounted) return;
    final revision = routeRevision;
    update(() {
      recheckRoute = false;
      routeError = null;
      checking = true;
    });
    try {
      final value = await bridge.invokeMethod<String>(force ? 'find' : 'check');
      if (!mounted || revision != routeRevision) return;
      if (value == null ||
          value.isEmpty ||
          (value == 'remote' && (force || !remoteEnabled))) {
        throw const FormatException();
      }
      markRoute(value);
      if (force && tab != 2) say('L20 conectado en $ip');
    } catch (e) {
      if (!mounted || revision != routeRevision) return;
      final message = e is PlatformException ? e.message : null;
      final error = message ?? 'No se pudo verificar el L20.';
      // A LAN-only search says nothing about an active remote connection.
      if (!force || !viaRemote || !online) {
        online = false;
        viaRemote = false;
        routeError = error;
      }
      if (force) say(error);
    } finally {
      update(() => checking = false);
      await refreshRouteIfNeeded();
    }
  }

  Future<void> configureEndpoint({bool fromToggle = false}) async {
    if (routeBusy || id.isEmpty) return;
    final revision = routeRevision;
    update(() => changingRoute = true);
    try {
      final saved = await editRemoteEndpoint(
        context,
        channel: bridge,
        initial: endpoint,
        fromToggle: fromToggle,
      );
      if (saved == null || !mounted) return;
      update(() {
        endpoint = saved;
        testError = null;
        testPassed = saved.isNotEmpty && routeRevision == revision;
        if (viaRemote || remoteEnabled) {
          online = false;
          viaRemote = false;
          routeError = null;
          recheckRoute = true;
        }
        if (saved.isEmpty) remoteEnabled = false;
      });
      if (saved.isEmpty) {
        say('Dirección eliminada. La conexión local se conserva.');
      } else {
        say(
          remoteEnabled
              ? 'Dirección verificada y guardada.'
              : 'Dirección guardada. Puedes activar Ruta alternativa.',
        );
      }
    } finally {
      update(() => changingRoute = false);
      await refreshRouteIfNeeded();
    }
  }

  Future<void> setRemote(bool enabled) async {
    if (routeBusy || id.isEmpty) return;
    if (enabled && endpoint.isEmpty) {
      await configureEndpoint(fromToggle: true);
      return;
    }
    update(() => changingRoute = true);
    try {
      final saved = await bridge.invokeMethod<bool>('setRemote', {
        'enabled': enabled,
      });
      if (saved != enabled) throw const FormatException();
      update(() {
        remoteEnabled = enabled;
        online = false;
        viaRemote = false;
        routeError = null;
        recheckRoute = true;
      });
    } catch (_) {
      say('No se pudo guardar la preferencia de conexión.');
    } finally {
      update(() => changingRoute = false);
      await refreshRouteIfNeeded();
    }
  }

  // This explicit status check is independent of the preferred connection.
  Future<void> testRemote() async {
    if (routeBusy || id.isEmpty || endpoint.isEmpty) return;
    final revision = routeRevision;
    update(() {
      testingRoute = true;
      testPassed = false;
      testError = null;
    });
    try {
      final ok = await bridge.invokeMethod<bool>('testRemote');
      if (!mounted || revision != routeRevision) return;
      if (ok != true) throw const FormatException();
      testPassed = true;
    } catch (e) {
      if (!mounted || revision != routeRevision) return;
      final message = e is PlatformException ? e.message : null;
      testError = message ?? 'El L20 no respondió por la ruta alternativa.';
    } finally {
      update(() => testingRoute = false);
      await refreshRouteIfNeeded();
    }
  }

  Future<void> persist() async {
    try {
      prepareLibrary(remotes);
      final encoded = jsonEncode(remotes);
      await bridge.invokeMethod('save', {'text': encoded});
      snapshot = encoded;
      String name = 'Elegir favorito';
      for (final r in remotes) {
        for (final b in buttons(r)) {
          if (b['fav'] == true) name = "${r['name']} · ${b['name']}";
        }
      }
      await bridge.invokeMethod('widget', {'text': name});
      update();
    } catch (_) {
      remotes = (jsonDecode(snapshot) as List).cast<Obj>();
      update(() => current = null);
      say('Error al guardar. Se recuperó la última copia guardada.');
    }
  }

  Future<List<String>?> form(
    String title,
    List<String> labels, {
    List<String> values = const [],
    int secret = -1,
    int multi = -1,
    String hint = '',
    String ok = 'Guardar',
  }) async {
    return askForm(
      context,
      title,
      labels,
      values: values,
      secret: secret,
      multi: multi,
      hint: hint,
      ok: ok,
    );
  }

  Future<void> profile() async {
    final f = await form(
      'Vincular L20',
      ['ID del dispositivo', 'Clave local'],
      values: [id],
      secret: 1,
      hint: 'Tuya LAN 3.3 · La IP se descubre automáticamente.',
    );
    if (f == null) return;
    await setProfile(f[0].trim(), f[1]);
  }

  Future<void> setProfile(String uid, String key) async {
    await bridge.invokeMethod('profile', {'id': uid, 'text': key});
    update(() {
      id = uid;
      if (current == null) tab = 2;
      ip = '';
      remoteEnabled = false;
      endpoint = '';
      invalidateRoute();
    });
    await check(true);
  }

  Future<void> add() async {
    final f = await askForm(
      context,
      'Nuevo control',
      ['Nombre'],
      template: true,
      hint: 'Dale un nombre, por ejemplo, TV Sala o Portón.',
    );
    if (f == null) return;
    if (f.isEmpty) {
      switchTab(3);
      return;
    }
    try {
      editing = false;
      current = {'name': label(f[0]), 'buttons': [], 'layout': f[1]};
      remotes.add(current!);
      await persist();
    } catch (_) {
      say('Escribe un nombre de hasta 60 caracteres.');
    }
  }

  Future<void> saveCatalogRemote(Obj remote) async {
    if (!mounted || busy || sending) return;
    remotes.add(remote);
    current = remote;
    tab = 0;
    editing = false;
    searching = false;
    searchField.clear();
    query = '';
    await persist();
    if (current == remote) say('${remote["name"]} se guardó en Mis controles.');
  }

  void replaceSlot(Obj b, String newName) {
    if (b['rf'] != true) return;
    final slots = rfSlots(current!);
    final old = slots.indexWhere((s) => plain(s) == plain(b['name']));
    if (old < 0) return;
    if (slots.indexed.any(
      (t) => t.$1 != old && plain(t.$2) == plain(newName),
    )) {
      invalid();
    }
    slots[old] = label(newName);
    current!['slots'] = slots;
  }

  Future<void> learn([String suggested = '']) async {
    if (id.isEmpty) {
      final pick = await choose('Vincula el L20 para aprender', [
        'Vincular L20',
        'Abrir archivo local',
      ]);
      if (pick == 0) await guardedProfile();
      if (pick == 1) await openFile();
      return;
    }
    if (buttons(current!).length >= 100) {
      say('Este control ya contiene 100 botones.');
      return;
    }
    final template =
        rfSlots(current!).isNotEmpty && displayType(current!) == 'Botonera';
    final selection = await choose(
      suggested.isEmpty ? 'Aprender señal' : 'Aprender $suggested',
      [
        if (!template) 'Infrarrojo · IR',
        'Radio · Automática',
        'Radio · 433.92 MHz',
      ],
    );
    if (selection == null) return;
    final f = template ? selection + 1 : selection;
    final rf = f != 0;
    await guarded(() async {
      update(() {
        learning = true;
        listening = false;
        online = false;
      });
      final code = await bridge.invokeMethod<String>('learn', {
        'rf': rf,
        'freq': f == 2 ? '433.92' : '0',
        'times': 1,
      });
      update(() {
        learning = false;
        listening = false;
        reviewing = true;
        status = 'Revisa los datos de la señal.';
      });
      final b = button('Botón', rf, code!);
      final fields = await form(
        'Señal recibida',
        ['Nombre', rf ? 'Repeticiones (1 a 6)' : 'Portadora en Hz'],
        values: [
          suggested,
          rf ? (displayType(current!) == 'Portón' ? '4' : '1') : '38000',
        ],
        hint: rf
            ? 'Confirma que corresponde a tu mando. El L20 puede devolver una captura anterior.'
            : '${pulses(b["code"]).length} intervalos. 38 kHz es una estimación para el teléfono.',
      );
      if (fields == null) return;
      if (template) {
        final next = plain(fields[0]);
        if (buttons(current!)
            .any((e) => e['rf'] == true && plain(e['name']) == next)) {
          say('Ya hay una tecla con ese nombre.');
          return;
        }
        if (suggested.isNotEmpty) {
          replaceSlot({'name': suggested, 'rf': true}, fields[0]);
        }
      }
      current!['buttons'].add(
        button(
          fields[0],
          rf,
          b['code'],
          times: rf ? int.parse(fields[1]) : 1,
          hz: rf ? 38000 : int.parse(fields[1]),
        ),
      );
      await persist();
    });
  }

  Future<int?> choose(String title, List<String> options, {String? selected}) =>
      chooseOption(context, title, options, selected: selected);
  Future<void> send(Obj b, {bool requireChoice = false, Obj? owner}) async {
    if (sending || choosingEmitter || busy) return;
    final rf = b['rf'] == true;
    final r = owner ?? current!;
    final gate =
        rf &&
        (gateName(r) || displayType(r) == 'Portón' || r['gateVersion'] == 1);
    if (id.isEmpty && (rf || !phone)) {
      final pick = await choose('Vincula un emisor para enviar', [
        'Vincular L20',
        'Abrir archivo local',
      ]);
      if (pick == 0) await guardedProfile();
      if (pick == 1) await openFile();
      return;
    }
    choosingEmitter = true;
    try {
      bool local = false;
      int trialHz = 0;
      if (rf) {
        if (!gate || requireChoice) {
          final pick = await choose('${r["name"]} · ${b["name"]}', [
            'Confirmar envío RF · L20 ×${b["times"]}',
          ]);
          if (pick == null) return;
        }
      } else if (r['source'] != 'l20' || id.isEmpty) {
        final hz = (b['hz'] as int?) ?? 38000;
        final plan = phone ? (await irPlans([hz]))[hz] : null;
        if (!mounted || busy) return;
        if (r['source'] == 'phone' &&
            phone &&
            plan?.trial != true &&
            plan?.unavailable != true) {
          local = true;
        } else {
          final target = await pickIr(
            context,
            '${r["name"]} · ${b["name"]}',
            plan,
            phone: phone,
            linked: id.isNotEmpty,
          );
          if (target == null) return;
          local = target == IrTarget.phone;
          if (local && plan != null && plan.trial) trialHz = plan.nearest;
        }
      }
      if (!mounted || busy) return;
      update(() => sending = true);
      HapticFeedback.selectionClick();
      final msg = await bridge.invokeMethod<String>(local ? 'phone' : 'send', {
        ...(Map.of(b)..remove('trialHz')),
        if (local) 'pulses': pulses(b['code']),
        if (local && trialHz != 0) 'trialHz': trialHz,
      });
      if (msg != null) say(msg);
    } on PlatformException catch (e) {
      say(e.message ?? 'Comprueba la conexión con el L20.');
    } catch (_) {
      say('No se pudo procesar la señal.');
    } finally {
      choosingEmitter = false;
      if (sending) {
        update(() => sending = false);
        await readStatus();
        await refreshRouteIfNeeded();
      }
    }
  }

  Future<void> share() async {
    final f = await form(
      'Compartir control',
      ['Contraseña de 12 caracteres o más'],
      secret: 0,
      ok: 'Compartir',
      hint: 'Quien lo importe podrá usar sus señales. Envía la contraseña por separado. El perfil del L20 queda fuera.',
    );
    if (f == null) return;
    if (f.first.length < 12) {
      say('Usa al menos 12 caracteres.');
      return;
    }
    final r = current!;
    final body = jsonEncode(remoteData(r));
    if (utf8.encode(body).length > 220000) {
      say('Control demasiado grande para compartir como texto.');
      return;
    }
    final data = await bridge.invokeMethod('seal', {
      'text': body,
      'password': f.first,
    });
    await bridge.invokeMethod('share', {'text': data});
  }

  Future<void> openFile() async {
    selectingFile = true;
    try {
      final content = await bridge.invokeMethod<String>('openFile');
      if (content != null) await importData(content);
    } on PlatformException catch (e) {
      say(e.message ?? 'No se pudo leer el archivo.');
    } finally {
      selectingFile = false;
      await refreshRouteIfNeeded();
    }
  }

  Future<void> exportFile({bool backup = false}) async {
    final fields = await form(
      backup ? 'Respaldar biblioteca' : 'Exportar control',
      ['Contraseña de 12 caracteres o más'],
      secret: 0,
      ok: 'Guardar archivo',
      hint: 'El archivo cifrado no incluye la clave del L20. Conserva la contraseña por separado.',
    );
    if (fields == null) return;
    if (fields.first.length < 12) {
      say('Usa al menos 12 caracteres.');
      return;
    }
    selectingFile = true;
    try {
      final payload = backup ? backupData(remotes) : remoteData(current!);
      final encrypted = await bridge.invokeMethod<String>('seal', {
        'text': jsonEncode(payload),
        'password': fields.first,
      });
      final saved = await bridge.invokeMethod<bool>('writeFile', {
        'text': encrypted,
        'backup': backup,
      });
      if (saved == true) say('Archivo cifrado guardado.');
    } catch (_) {
      say('No se pudo exportar el archivo.');
    } finally {
      selectingFile = false;
      await refreshRouteIfNeeded();
    }
  }

  Future<void> pin([Obj? selected]) async {
    if (!remotes.any((r) => buttons(r).isNotEmpty)) {
      say('Guarda un botón para crear un widget.');
      return;
    }
    try {
      if (await bridge.invokeMethod<bool>('pin', {'id': selected?['id']}) ==
          true) {
        return;
      }
    } catch (_) {}
    await form(
      'Añadir widget',
      [],
      ok: 'Listo',
      hint: 'Mantén pulsado el escritorio, entra en Widgets y busca X04G Remote. Selecciona el dispositivo y el botón.',
    );
  }

  Future<void> ipHint() async {
    if (id.isEmpty) {
      say('Vincula el perfil del L20 primero.');
      return;
    }
    final f = await form(
      'Comprobar IP local',
      ['Dirección IPv4'],
      values: [ip],
      ok: 'Verificar',
      hint: 'Solo se guardará si la clave del L20 coincide. La búsqueda automática seguirá activa.',
    );
    if (f == null) return;
    final v = f.first.trim();
    final parts = v.split('.');
    if (parts.length != 4 ||
        parts.any(
          (s) => !RegExp(r'^[0-9]{1,3}$').hasMatch(s) || int.parse(s) > 255,
        )) {
      say('Introduce una dirección IPv4 válida.');
      return;
    }
    await guarded(() async {
      final value = await bridge.invokeMethod<String>('ipHint', {'text': v});
      if (value == null || value.isEmpty || value == 'remote') {
        throw const FormatException();
      }
      markRoute(value);
      say('L20 verificado en $ip');
    });
  }

  Future<void> adjustIr(bool enabled) async {
    if (changingIr || busy || sending) return;
    update(() => changingIr = true);
    try {
      final saved = await bridge.invokeMethod<bool>('irExtended', {
        'enabled': enabled,
      });
      if (saved != enabled) throw const FormatException();
      update(() => extendedIr = enabled);
    } catch (_) {
      say('No se pudo guardar el ajuste de infrarrojo.');
    } finally {
      update(() => changingIr = false);
    }
  }

  Future<void> showLab() async {
    if (busy || sending) return;
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (context) => const RfLab()));
  }

  Future<void> diagnostic() async {
    if (!phone) {
      say('Android no ofrece acceso al emisor IR de este teléfono.');
      return;
    }
    if (id.isEmpty) {
      say('Vincula el L20 para hacer la prueba óptica.');
      return;
    }
    if (await form(
          'Prueba óptica',
          [],
          ok: 'Probar',
          hint: 'Apunta el emisor del teléfono hacia el L20 a unos centímetros. El teléfono emitirá un patrón aleatorio a 38 kHz. El L20 solo escuchará. No pulses otros mandos.',
        ) ==
        null) {
      return;
    }
    await guarded(() async {
      update(() {
        online = false;
        learning = true;
        status = 'Comparando la señal del teléfono y la lectura del L20…';
      });
      final ok = await bridge.invokeMethod<bool>('optical');
      say(
        ok == true
            ? 'Patrón recibido y verificado por el L20.'
            : 'El patrón no coincide. Comprueba la orientación y repite.',
      );
    });
  }

  Future<void> importData([String? file]) async {
    final fileSealed = file?.trim().startsWith('XREMOTE1.') == true;
    final f = file != null
        ? (fileSealed
              ? await form(
                  'Abrir archivo',
                  ['Contraseña'],
                  secret: 0,
                  ok: 'Descifrar',
                )
              : [''])
        : await form(
            'Importar',
            ['XREMOTE1, JSON o Base64 RF', 'Contraseña si está cifrado'],
            multi: 0,
            secret: 1,
            ok: 'Revisar',
            hint: 'Pega un control compartido o un perfil cifrado del L20.',
          );
    if (f == null) return;
    try {
      String text = (file ?? f.first).trim();
      if (text.length > (file == null ? 350000 : 12 * 1024 * 1024)) invalid();
      final sealed = text.startsWith('XREMOTE1.');
      if (sealed) {
        text = await bridge.invokeMethod('unseal', {
          'text': text,
          'password': f.last,
        });
      }
      final data = !sealed && !text.startsWith('{')
          ? {'code': text}
          : jsonDecode(text);
      if (sealed && data['kind'] == 'L20') {
        if (await form(
              'Perfil privado',
              [],
              hint: 'Se sustituirá la vinculación del L20 en este teléfono.',
              ok: 'Vincular',
            ) !=
            null) {
          await setProfile(data['id'], data['key']);
        }
        return;
      }
      if (sealed && data['kind'] == 'library') {
        final restored = readBackup(data);
        if (await form(
              'Restaurar biblioteca',
              [],
              hint:
                  'Se añadirán ${restored.length} controles. Conservarás los que ya tienes y tu favorito.',
              ok: 'Añadir',
            ) ==
            null) {
          return;
        }
        remotes.addAll(restored);
        tab = 0;
        current = null;
        await persist();
        return;
      }
      final r = parseRemote(data);
      prepareLibrary([r]);
      final name = await form(
        'Importar control',
        ['Nombre'],
        values: [r['name']],
        hint: '${count(r)}. No se enviarán señales.',
        ok: 'Importar',
      );
      if (name == null) return;
      r['name'] = label(name.first);
      remotes.add(r);
      tab = 0;
      editing = false;
      current = r;
      await persist();
    } catch (_) {
      say('Revisa el formato o la contraseña.');
    }
  }

  Future<void> favorite(Obj b) async {
    final was = b['fav'] == true;
    for (final r in remotes) {
      for (final btn in buttons(r)) {
        btn.remove('fav');
      }
    }
    if (!was) b['fav'] = true;
    await persist();
    if (current != null) {
      say(
        was
            ? 'Favorito eliminado del inicio.'
            : '${b["name"]} está en Mis controles.',
      );
    }
  }

  Future<void> remove(Obj? b) async {
    if (await form(
          '¿Eliminar ${(b ?? current!)["name"]}?',
          [],
          hint: 'Se eliminará de esta biblioteca.',
          ok: 'Eliminar',
        ) ==
        null) {
      return;
    }
    if (b == null) {
      editing = false;
      remotes.remove(current);
      current = null;
    } else {
      current!['buttons'].remove(b);
    }
    await persist();
  }

  Future<void> guardedProfile() async {
    try {
      await profile();
    } catch (_) {
      say('Revisa el ID y la clave local de 16 bytes.');
    }
  }

  Future<void> editButton(Obj b) async {
    final choice = await choose(b['name'], [
      'Crear widget',
      'Editar botón',
      'Mover al inicio',
      b['fav'] == true ? 'Quitar favorito' : 'Marcar favorito',
      'Eliminar botón',
    ]);
    if (choice == null) return;
    if (choice == 0) {
      await pin(b);
      return;
    }
    if (choice == 4) {
      await remove(b);
      return;
    }
    if (choice == 3) {
      await favorite(b);
      return;
    }
    if (choice == 2) {
      final bs = current!['buttons'] as List;
      bs.remove(b);
      bs.insert(0, b);
      final slots = rfSlots(current!);
      final pos = slots.indexWhere((s) => plain(s) == plain(b['name']));
      if (b['rf'] == true && pos > 0) {
        final target = slots.removeAt(pos);
        slots.insert(0, target);
        current!['slots'] = slots;
      }
      await persist();
      return;
    }
    final rf = b['rf'] == true;
    final f = await form(
      'Editar botón',
      ['Nombre', rf ? 'Repeticiones de 1 a 6' : 'Portadora en Hz'],
      values: [b['name'], (rf ? b['times'] : b['hz']).toString()],
    );
    if (f == null) return;
    try {
      if (rf && rfSlots(current!).isNotEmpty) {
        if (buttons(current!).any(
          (e) =>
              e != b && e['rf'] == true && plain(e['name']) == plain(f.first),
        )) {
          say('Ya hay una tecla con ese nombre.');
          return;
        }
        replaceSlot(b, f.first);
      }
      b.addAll(
        button(
          f[0],
          rf,
          b['code'],
          times: rf ? int.parse(f[1]) : 1,
          hz: rf ? 38000 : int.parse(f[1]),
        ),
      );
      await persist();
    } catch (_) {
      say('Revisa el nombre y el valor.');
    }
  }

  Future<void> editRemote(Obj r) async {
    final choice = await choose('Personalizar mando', [
      'Diseño del mando',
      'Cambiar nombre',
      'Botones y widgets',
      'Compartir control cifrado',
      'Exportar archivo',
      'Eliminar control',
    ]);
    if (choice == null) return;
    if (choice == 0) {
      final k = await choose(
        'Diseño del mando',
        layouts,
        selected: r['layout'] ?? layouts.first,
      );
      if (k != null) {
        r['layout'] = layouts[k];
        await persist();
      }
    } else if (choice == 1) {
      final f = await form('Cambiar nombre', ['Nombre'], values: [r['name']]);
      if (f == null) return;
      try {
        r['name'] = label(f.first);
        await persist();
      } catch (_) {
        say('Revisa el nombre.');
      }
    } else if (choice == 2) {
      final items = buttons(r).toList();
      if (items.isEmpty) {
        say('Primero aprende un botón.');
        return;
      }
      final i = await choose('Botones y widgets', [
        for (final b in items) b['name'],
      ]);
      if (i != null) await editButton(items[i]);
    } else if (choice == 3) {
      await safeShare();
    } else if (choice == 4) {
      await exportFile();
    } else {
      await remove(null);
    }
  }

  Future<void> safeShare() async {
    try {
      await share();
    } catch (_) {
      say('No se pudo compartir.');
    }
  }

  Future<void> pickSource(Obj r) async {
    final options = {
      'ask': 'Preguntar al enviar',
      if (phone) 'phone': 'Infrarrojo del teléfono',
      if (id.isNotEmpty) 'l20': 'Infrarrojo del L20',
    };
    final i = await choose(
      'Emisor de este mando',
      options.values.toList(),
      selected: options[r['source']] ?? options['ask'],
    );
    if (i != null) {
      r['source'] = options.keys.elementAt(i);
      await persist();
    }
  }

  void openRemote(Obj r) {
    FocusManager.instance.primaryFocus?.unfocus();
    update(() {
      editing = false;
      current = r;
    });
  }

  void switchTab(int i) {
    if (busy || sending) return;
    update(() {
      tab = i;
      current = null;
      editing = false;
      searching = false;
      query = '';
      searchField.clear();
    });
    if (i == 1) refreshWidgets();
    if (i == 2) readStatus();
  }

  void back() {
    if (busy || sending) return;
    if (tab == 3 && catalogKey.currentState?.stepBack() == true) return;
    if (editing) {
      update(() => editing = false);
    } else if (current != null) {
      update(() => current = null);
    } else {
      switchTab(0);
    }
  }

  Future<void> refreshWidgets() async {
    final revision = ++widgetQuery;
    try {
      final data = await bridge.invokeListMethod<dynamic>('listWidgets');
      if (revision != widgetQuery) return;
      final result = [
        for (final item in data ?? []) Map<String, dynamic>.from(item as Map),
      ];
      update(() {
        widgets = result;
        widgetError = false;
        widgetsLoaded = true;
      });
    } catch (_) {
      if (revision == widgetQuery) update(() => widgetError = true);
    }
  }

  Future<void> editWidget(int number) async {
    try {
      if (await bridge.invokeMethod<bool>('editWidget', {'id': number}) ==
          true) {
        return;
      }
    } catch (_) {}
    await refreshWidgets();
    say('No se pudo abrir el widget. Comprueba que siga en el escritorio.');
  }

  Future<void> fileMenu() async {
    final i = await choose('Archivos locales', [
      'Abrir archivo local',
      'Importar control o perfil',
      if (remotes.isNotEmpty) 'Respaldar biblioteca',
    ]);
    if (i == 0) await openFile();
    if (i == 1) await importData();
    if (i == 2) await exportFile(backup: true);
  }

  Widget titleRow(String title, [List<Widget> actions = const []]) => Padding(
    padding: const EdgeInsets.only(bottom: 16, top: 6),
    child: Row(
      children: [
        Expanded(child: Text(title, style: headline)),
        ...actions,
      ],
    ),
  );
  Widget section(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 24, 0, 10),
    child: Text(text, style: strong.copyWith(fontSize: 17)),
  );

  Widget favoritePanel(Obj r, Obj b) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          colors: [ink, Color(0xff1e414b)],
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
        ),
      ),
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Positioned(
            right: 4,
            child: GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onTap: sending ? null : () => openRemote(r),
              child: ProductArt(
                product(r),
                size: MediaQuery.sizeOf(context).width < 365 ? 112 : 144,
                dark: true,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.star_rounded, color: mint, size: 17),
                    SizedBox(width: 6),
                    Text(
                      'FAVORITO',
                      style: TextStyle(
                        color: mint,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                Semantics(
                  button: true,
                  hint: 'Abrir mando',
                  child: GestureDetector(
                    onTap: sending ? null : () => openRemote(r),
                    behavior: HitTestBehavior.opaque,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 52),
                      child: FractionallySizedBox(
                        widthFactor: .62,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                r['name'],
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: headline.copyWith(
                                  color: Colors.white,
                                  fontSize: 25,
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: Colors.white70,
                              size: 22,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                FractionallySizedBox(
                  widthFactor: .55,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: mint,
                      foregroundColor: ink,
                      disabledBackgroundColor: sea,
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    onPressed: sending ? null : () => send(b, owner: r),
                    child: sending
                        ? const SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                b['rf'] == true
                                    ? Icons.sensors
                                    : Icons.settings_remote_outlined,
                                size: 21,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  b['name'],
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: strong.copyWith(fontSize: 15),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> library() {
    final q = plain(query);
    final matches = remotes
        .where(
          (r) =>
              q.isEmpty ||
              plain(r['name']).contains(q) ||
              buttons(r).any((b) => plain(b['name']).contains(q)),
        )
        .toList();
    final favorite = forFavorite().firstOrNull;
    final shown = matches
        .where((r) => searching || !identical(r, favorite?.$1))
        .toList();
    return [
      if (!searching)
        titleRow('Mis controles', [
          if (remotes.isNotEmpty) ...[
            IconButton(
              tooltip: 'Buscar controles',
              icon: const Icon(Icons.search_rounded, size: 25),
              onPressed: () => update(() => searching = true),
            ),
            const SizedBox(width: 4),
            IconButton.filled(
              tooltip: 'Nuevo control',
              style: IconButton.styleFrom(
                backgroundColor: green,
                minimumSize: const Size.square(48),
              ),
              icon: const Icon(Icons.add_rounded),
              onPressed: add,
            ),
          ],
        ])
      else ...[
        TextField(
          controller: searchField,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: (s) => update(() => query = s),
          decoration: InputDecoration(
            fillColor: Colors.white,
            hintText: 'Buscar mando o botón',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(
              tooltip: 'Cerrar búsqueda',
              onPressed: () => switchTab(0),
              icon: const Icon(Icons.close_rounded),
            ),
          ),
        ),
        gap,
      ],
      if (remotes.isEmpty) ...[
        Group([
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: ProductArt(Product.remote, size: 96)),
                gap,
                Text(
                  'Tu primer control',
                  style: headline.copyWith(fontSize: 22),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Busca un mando en el catálogo, aprende señales con el L20 o abre una copia guardada.',
                  style: small,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 22),
                FilledButton.icon(
                  onPressed: () => switchTab(3),
                  icon: const Icon(Icons.library_books_outlined),
                  label: const Text('Explorar catálogo'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: add,
                  icon: const Icon(Icons.add),
                  label: const Text('Nuevo control'),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: openFile,
                  icon: const Icon(Icons.folder_open_rounded),
                  label: const Text('Abrir archivo local'),
                ),
              ],
            ),
          ),
        ]),
        const SizedBox(height: 6),
        TextButton.icon(
          onPressed: importData,
          icon: const Icon(Icons.content_paste_rounded, size: 19),
          label: const Text('Importar control o perfil'),
        ),
      ] else ...[
        if (!searching && favorite != null) ...[
          favoritePanel(favorite.$1, favorite.$2),
          if (shown.isNotEmpty) section('Otros controles'),
        ],
        if (shown.isNotEmpty)
          Group([
            for (final r in shown)
              EntryRow(
                ProductArt(product(r), size: 50),
                r['name'],
                librarySummary(r),
                sending ? null : () => openRemote(r),
              ),
          ]),
        if (searching && matches.isEmpty) ...[
          const SizedBox(height: 36),
          const Icon(Icons.search_off_rounded, size: 42, color: muted),
          gap,
          const Text(
            'Sin coincidencias',
            textAlign: TextAlign.center,
            style: strong,
          ),
          const SizedBox(height: 6),
          const Text(
            'Prueba con el nombre del control o de una tecla.',
            style: small,
            textAlign: TextAlign.center,
          ),
        ],
        if (!searching && favorite == null) ...[
          gap,
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Icon(Icons.star_outline_rounded, size: 20, color: green),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Mantén pulsada una tecla y márcala como favorita para usarla desde aquí.',
                    style: small,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    ];
  }

  Iterable<(Obj, Obj)> forFavorite() sync* {
    for (final r in remotes) {
      for (final b in buttons(r)) {
        if (b['fav'] == true) yield (r, b);
      }
    }
  }

  List<Widget> details(Obj r) {
    final bs = buttons(r).toList();
    final tv = displayType(r) == 'Televisión';
    final hasIr = bs.any((b) => b['rf'] == false);
    final template = displayType(r) == 'Botonera' && rfSlots(r).isNotEmpty;
    final simple = !tv && !template && bs.length <= 1;
    final height = MediaQuery.sizeOf(context).height;
    final hint = template
        ? 'Toca + para aprender con el L20. Mantén pulsada una tecla guardada para editarla.'
        : tv && bs.length < 16
        ? 'Toca una tecla libre para aprenderla. Mantén pulsada una tecla guardada para editarla.'
        : bs.isEmpty
        ? 'Acerca el mando al L20 para aprender tu primera señal.'
        : 'Mantén pulsada una tecla para editarla.';
    final source = r['source'];
    final connected =
        online && (!hasIr || source != 'phone') ||
        phone && hasIr && source != 'l20';
    return [
      if (editing) ...[
        DecoratedBox(
          decoration: BoxDecoration(
            color: sea,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Toca una tecla para editarla sin enviar la señal.',
                    style: small,
                  ),
                ),
                TextButton(
                  onPressed: () => update(() => editing = false),
                  child: const Text('Listo'),
                ),
              ],
            ),
          ),
        ),
        gap,
      ],
      if (simple && !editing)
        SizedBox(height: ((height - 550) * .33).clamp(0.0, 128.0)),
      Handset(
        remote: r,
        onTap: send,
        onHold: editButton,
        onLearn: learn,
        onWidget: () => pin(bs.firstOrNull),
        onEdit: () => editRemote(r),
        onSource: () => pickSource(r),
        source: source == 'phone'
            ? 'IR · Teléfono'
            : source == 'l20'
            ? 'IR · L20'
            : 'Elegir emisor IR',
        sending: sending,
        connected: connected,
        editing: editing,
      ),
      const SizedBox(height: 24),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 10,
        runSpacing: 6,
        children: [
          if (!editing && (displayType(r) == 'Portón' || gateName(r)))
            TextButton.icon(
              onPressed: sending ? null : showLab,
              icon: const Icon(Icons.science_outlined, size: 21),
              label: const Text('Prueba RF'),
            ),
          if (bs.length == 1)
            Tooltip(
              message: 'Favorito del widget',
              child: TextButton.icon(
                onPressed: sending ? null : () => favorite(bs.first),
                icon: Icon(
                  bs.first['fav'] == true
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  size: 21,
                ),
                label: const Text('Favorito'),
              ),
            ),
          OutlinedButton.icon(
            onPressed: sending ? null : learn,
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('Aprender botón'),
          ),
        ],
      ),
      if (!editing)
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
          child: Text(hint, textAlign: TextAlign.center, style: small),
        ),
    ];
  }

  List<Widget> widgetPage() {
    final buttonsById = {
      for (final r in remotes)
        for (final b in buttons(r)) b['id']: (r, b),
    };
    return [
      titleRow('Mis widgets', [
        IconButton(
          tooltip: 'Actualizar widgets',
          icon: const Icon(Icons.refresh_rounded),
          onPressed: refreshWidgets,
        ),
      ]),
      if (widgetError) ...[
        const Text(
          'No se pudo consultar el escritorio. Desliza hacia abajo para actualizar.',
          style: small,
        ),
        gap,
      ] else if (!widgetsLoaded) ...[
        const LinearProgressIndicator(),
      ] else if (widgets.isEmpty) ...[
        Group([
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 28, 26, 24),
            child: Column(
              children: [
                const ProductArt(Product.widgets, size: 112),
                gap,
                Text(
                  'Un botón, un espacio',
                  textAlign: TextAlign.center,
                  style: headline.copyWith(fontSize: 21),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Elige el control, la tecla y los colores. Al tocar el widget en tu escritorio enviarás la señal directamente.',
                  textAlign: TextAlign.center,
                  style: small,
                ),
              ],
            ),
          ),
        ]),
      ] else ...[
        Group([
          for (final w in widgets)
            Builder(
              builder: (ctx) {
                final pair = buttonsById[w['target']];
                final String name = pair == null
                    ? w['description'] ?? 'Configurar botón'
                    : '${pair.$1["name"]} · ${pair.$2["name"]}';
                final tag = w['label'] ?? '';
                return EntryRow(
                  w['image'] != null
                      ? Image.memory(w['image'], height: 52, width: 52)
                      : const Icon(Icons.widgets_outlined, color: green),
                  name,
                  pair == null
                      ? 'Elige un botón para volver a vincularlo.'
                      : [
                          if (tag != '') tag,
                          w['phone'] == true ? 'Teléfono' : 'L20',
                          pair.$2['rf'] == true ? 'RF' : 'IR',
                        ].join('  ·  '),
                  () => editWidget(w['id']),
                  trailing: const Icon(
                    Icons.edit_outlined,
                    color: green,
                    size: 20,
                  ),
                );
              },
            ),
        ]),
        const SizedBox(height: 12),
        const Text(
          'Toca un widget aquí para editarlo. En el escritorio, un toque envía la señal.',
          style: small,
        ),
      ],
      const SizedBox(height: 22),
      if (buttonsById.isEmpty) ...[
        FilledButton.icon(
          onPressed: () => switchTab(0),
          icon: const Icon(Icons.settings_remote_outlined),
          label: const Text('Ir a controles'),
        ),
        const SizedBox(height: 12),
        const Text(
          'Guarda una tecla antes de crear el widget.',
          style: small,
          textAlign: TextAlign.center,
        ),
      ] else
        FilledButton.icon(
          onPressed: pin,
          icon: const Icon(Icons.add),
          label: const Text('Crear widget'),
        ),
    ];
  }

  String get connection => checking
      ? 'Buscando…'
      : online
      ? (viaRemote ? 'Remoto' : 'Local')
      : id.isEmpty
      ? 'Sin vincular'
      : 'Sin conexión';
  Widget statusChip() => TextButton.icon(
    onPressed: () => switchTab(2),
    style: TextButton.styleFrom(
      foregroundColor: online ? green : muted,
      padding: const EdgeInsets.symmetric(horizontal: 8),
    ),
    icon: checking
        ? const SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(
            online
                ? (viaRemote ? Icons.cloud_done_outlined : Icons.wifi_rounded)
                : id.isEmpty
                ? Icons.link_off_rounded
                : Icons.wifi_off_rounded,
            size: 17,
          ),
    label: Text(
      'L20 · $connection',
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      overflow: TextOverflow.ellipsis,
    ),
  );
  String get routeCaption {
    if (id.isEmpty) return 'Vincula el L20 para usar tus mandos IR y RF.';
    if (checking) return 'Comprobando la conexión con el L20…';
    if (!online) return routeError ?? 'Comprueba tu conexión con el L20.';
    return viaRemote
        ? 'Conexión cifrada  ·  ${Uri.tryParse(endpoint)?.authority ?? endpoint}'
        : 'Red local  ·  $ip';
  }

  Widget routeTestRow() {
    final caption = testingRoute
        ? 'Consultando el L20 por la ruta alternativa…'
        : testPassed
        ? 'El L20 respondió por la ruta alternativa. Solo se consultó el estado.'
        : testError ?? 'Solo consulta el estado del L20. No mueve el portón.';
    return EntryRow(
      Icon(
        testPassed
            ? Icons.check_circle_outline_rounded
            : testError != null
            ? Icons.error_outline_rounded
            : Icons.verified_user_outlined,
        color: testError == null ? green : danger,
      ),
      'Probar ruta alternativa',
      caption,
      routeBusy ? null : testRemote,
      trailing: testingRoute
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
    );
  }

  Widget networkSettings() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Group([
        EntryRow(
          Icon(
            viaRemote && online
                ? Icons.cloud_done_outlined
                : Icons.router_outlined,
            size: 28,
            color: online ? green : muted,
          ),
          'L20 · $connection',
          routeCaption,
          id.isEmpty || routeBusy ? null : () => check(false),
          trailing: id.isEmpty
              ? null
              : checking
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Tooltip(
                  message: 'Comprobar conexión',
                  child: Icon(Icons.refresh_rounded, color: green),
                ),
        ),
      ]),
      if (id.isNotEmpty) ...[
        section('Redes de conexión'),
        Group([
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              children: [
                const Expanded(child: Text('Red local', style: strong)),
                const SizedBox(width: 8),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: sea,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: Text(
                      'Prioritaria',
                      style: small.copyWith(
                        color: green,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          HomeWifiPicker(
            disabled: routeBusy,
            onChanged: () async {
              if (!mounted) return;
              update(() {
                invalidateRoute();
                recheckRoute = true;
              });
              await refreshRouteIfNeeded();
            },
          ),
          EntryRow(
            const Icon(Icons.lan_outlined, color: green),
            'Comprobar IP local',
            (online && !viaRemote) || ip.isEmpty
                ? 'Introducir dirección manualmente'
                : 'Última IP local · $ip',
            routeBusy ? null : ipHint,
          ),
          EntryRow(
            const Icon(Icons.sync_rounded, color: green),
            'Buscar en la red',
            'Detectar y actualizar la IP local',
            routeBusy ? null : () => check(true),
          ),
        ]),
        gap,
        Group([
          SwitchListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 5, 10, 5),
            title: const Text('Ruta alternativa', style: strong),
            subtitle: const Text(
              'Fuera de casa, la app y los widgets pueden usar tu servidor HTTPS para conectarse al L20.',
              style: small,
            ),
            value: remoteEnabled,
            onChanged: routeBusy ? null : setRemote,
          ),
          EntryRow(
            const Icon(Icons.lock_outline_rounded, color: green),
            'Dirección remota',
            endpoint.isEmpty ? 'Configurar dirección HTTPS' : endpoint,
            routeBusy ? null : () => configureEndpoint(),
            trailing: const Icon(Icons.edit_outlined, color: muted, size: 20),
          ),
          if (endpoint.isNotEmpty) routeTestRow(),
        ]),
      ],
    ],
  );

  List<Widget> devices() => [
    titleRow('Dispositivos'),
    networkSettings(),
    if (id.isNotEmpty) section('Vinculación') else gap,
    Group([
      EntryRow(
        const Icon(Icons.key_outlined, color: green),
        id.isEmpty ? 'Vincular L20' : 'Perfil del L20',
        id.isEmpty ? 'Introducir ID y clave local' : 'Actualizar credenciales',
        changingRoute || testingRoute ? null : guardedProfile,
      ),
      EntryRow(
        const Icon(Icons.folder_open_outlined, color: green),
        'Abrir archivo local',
        'Perfil privado, mando o respaldo',
        changingRoute || testingRoute ? null : openFile,
      ),
    ]),
    section('Este teléfono'),
    Group([
      EntryRow(
        const Icon(Icons.science_outlined, color: green),
        'Laboratorio RF',
        '8 perfiles experimentales · Escucha opcional del L20',
        showLab,
      ),
      EntryRow(
        const Icon(Icons.phone_android, color: green),
        'Infrarrojo del teléfono',
        [
          if (deviceName.isNotEmpty) deviceName,
          phone ? 'Emisor disponible' : 'Sin emisor compatible',
          if (carriers.isNotEmpty)
            carriers
          else if (phone)
            'Android no indicó el rango de frecuencias.',
          if (phone) 'Se ajustan automáticamente diferencias de hasta el 1 %.',
        ].join('\n'),
        null,
      ),
      if (phone)
        EntryRow(
          const Icon(Icons.sensors_rounded, color: green),
          'Prueba óptica',
          'Del teléfono al L20 con un patrón de prueba',
          diagnostic,
        ),
      if (phone)
        SwitchListTile(
          contentPadding: const EdgeInsets.fromLTRB(16, 5, 10, 5),
          title: const Text('Ajuste ampliado', style: strong),
          subtitle: const Text(
            'Permite diferencias de hasta el 6 % al usar el teléfono, también en widgets. Actívalo si la prueba funcionó.',
            style: small,
          ),
          value: extendedIr,
          onChanged: changingIr ? null : adjustIr,
        ),
    ]),
    if (lastAction.isNotEmpty) ...[
      section('Actividad'),
      Group([
        EntryRow(
          const Icon(Icons.history, color: green),
          'Última orden',
          lastAction,
          readStatus,
          trailing: const Icon(Icons.refresh, color: green),
        ),
      ]),
    ],
    section('Biblioteca'),
    Group([
      EntryRow(
        const Icon(Icons.widgets_outlined, color: green),
        'Widget de inicio',
        'Ver y personalizar botones',
        () => switchTab(1),
      ),
      EntryRow(
        const Icon(Icons.content_paste_rounded, color: green),
        'Importar control o perfil',
        'Pegar texto compartido',
        importData,
      ),
      if (remotes.isNotEmpty)
        EntryRow(
          const Icon(Icons.inventory_2_outlined, color: green),
          'Respaldar biblioteca',
          'Guardar una copia cifrada',
          () => exportFile(backup: true),
        ),
    ]),
    gap,
    const Text(
      'La app verifica la conexión al volver y antes de enviar una orden. Para aprender señales y hacer pruebas ópticas, usa el WiFi de casa.',
      style: small,
    ),
  ];

  Widget working() => SingleChildScrollView(
    padding: const EdgeInsets.all(32),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (listening)
          TweenAnimationBuilder<double>(
            duration: const Duration(seconds: 30),
            tween: Tween(begin: 30.0, end: 0.0),
            builder: (ctx, value, child) => SizedBox.square(
              dimension: 122,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CircularProgressIndicator(
                    value: value / 30,
                    strokeWidth: 7,
                    backgroundColor: line,
                    color: green,
                    strokeCap: StrokeCap.round,
                  ),
                  Center(child: Text('${value.ceil()} s', style: headline)),
                ],
              ),
            ),
          )
        else if (reviewing)
          const Icon(Icons.check_circle_outline_rounded, color: green, size: 52)
        else
          const CircularProgressIndicator(),
        const SizedBox(height: 30),
        if (listening) ...[const Text('Escuchando', style: headline), gap],
        Semantics(
          liveRegion: true,
          child: Text(status, textAlign: TextAlign.center, style: strong),
        ),
        if (learning) ...[
          const SizedBox(height: 28),
          OutlinedButton(
            onPressed: () => bridge.invokeMethod('cancel'),
            child: const Text('Cancelar captura'),
          ),
        ],
      ],
    ),
  );
  PreferredSizeWidget bar() {
    final r = current;
    if (r != null) {
      final bs = buttons(r);
      return AppBar(
        leading: BackButton(onPressed: back),
        titleSpacing: 0,
        title: Text(
          r['name'],
          style: strong.copyWith(fontSize: 20),
          overflow: TextOverflow.ellipsis,
        ),
        actions: busy
            ? []
            : [
                if (bs.isNotEmpty)
                  IconButton(
                    tooltip: editing ? 'Terminar edición' : 'Editar teclas',
                    color: editing ? green : ink,
                    onPressed: sending
                        ? null
                        : () => update(() => editing = !editing),
                    icon: Icon(
                      editing ? Icons.done_rounded : Icons.edit_outlined,
                    ),
                  ),
                if (bs.isNotEmpty)
                  IconButton(
                    tooltip: 'Crear widget',
                    onPressed: sending ? null : () => pin(bs.first),
                    icon: const Icon(Icons.widgets_outlined),
                  ),
                IconButton(
                  tooltip: 'Opciones',
                  onPressed: sending ? null : () => editRemote(r),
                  icon: const Icon(Icons.more_vert_rounded),
                ),
              ],
      );
    }
    return AppBar(
      automaticallyImplyLeading: false,
      titleSpacing: 20,
      title: Row(
        children: [
          const Icon(Icons.sensors_rounded, color: green, size: 26),
          const SizedBox(width: 6),
          Text(
            'X04G',
            style: strong.copyWith(fontSize: 18, letterSpacing: -.6),
            textScaler: TextScaler.noScaling,
          ),
          if (!busy && loaded && tab != 2)
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: statusChip(),
              ),
            )
          else
            const Spacer(),
          if (!busy && loaded && tab == 0)
            IconButton(
              tooltip: 'Archivos locales',
              onPressed: fileMenu,
              icon: const Icon(Icons.folder_open_rounded, size: 23),
            ),
        ],
      ),
    );
  }

  Widget body() {
    if (!loaded) {
      return failedLoad
          ? FilledButton(
              onPressed: load,
              child: const Text('Reabrir biblioteca'),
            )
          : const CircularProgressIndicator();
    }
    if (busy) return working();
    if (current == null && tab == 3) {
      return CatalogPage(
        key: catalogKey,
        repository: catalog,
        save: saveCatalogRemote,
        test: (b) => send(b, owner: {'name': 'Probar IR'}),
        canTest: id.isNotEmpty || phone,
        phone: phone,
        savedNames: [for (final r in remotes) r['name'] as String],
      );
    }
    final list = ListView(
      key: PageStorageKey(current ?? tab),
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(18, current == null ? 6 : 12, 18, 30),
      children: current != null
          ? details(current!)
          : tab == 0
          ? library()
          : tab == 1
          ? widgetPage()
          : devices(),
    );
    return current == null && tab == 1
        ? RefreshIndicator(onRefresh: refreshWidgets, child: list)
        : list;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: current == null && !busy && !sending && !searching && tab == 0,
    onPopInvokedWithResult: (did, result) {
      if (!did) back();
    },
    child: Scaffold(
      appBar: bar(),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 610),
            child: body(),
          ),
        ),
      ),
      bottomNavigationBar: current != null || busy || !loaded
          ? null
          : NavigationBar(
              selectedIndex: navTabs.indexOf(tab),
              onDestinationSelected: (i) => switchTab(navTabs[i]),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.settings_remote_outlined),
                  selectedIcon: Icon(Icons.settings_remote_rounded),
                  label: 'Controles',
                ),
                NavigationDestination(
                  icon: Icon(Icons.library_books_outlined),
                  selectedIcon: Icon(Icons.library_books_rounded),
                  label: 'Catálogo',
                ),
                NavigationDestination(
                  icon: Icon(Icons.widgets_outlined),
                  selectedIcon: Icon(Icons.widgets_rounded),
                  label: 'Widgets',
                ),
                NavigationDestination(
                  icon: Icon(Icons.router_outlined),
                  selectedIcon: Icon(Icons.router_rounded),
                  label: 'Dispositivos',
                ),
              ],
            ),
    ),
  );
}
