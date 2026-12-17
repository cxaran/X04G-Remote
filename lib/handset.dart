import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'model.dart';

const _ink = Color(0xff172832),
    _deep = Color(0xff0d1c25),
    _mint = Color(0xff90f0d1),
    _coral = Color(0xffff725b),
    _dim = Color(0xff92a5ae),
    _keys = Color(0xff364d59);
const _aliases = <String, List<String>>{
  'Encendido': [
    'power',
    'on/off',
    'encender',
    'apagar',
    'encender/apagar',
    'on',
    'prender',
  ],
  'Entrada': ['source', 'input', 'fuente', 'hdmi'],
  'Silencio': ['mute', 'mutear', 'silenciar'],
  'Arriba': ['up', '↑'],
  'Abajo': ['down', '↓'],
  'Izquierda': ['left', '←'],
  'Derecha': ['right', '→'],
  'OK': ['enter', 'aceptar', 'seleccionar', 'centro', 'select'],
  'Inicio': ['home', 'casa'],
  'Atrás': ['volver', 'back', 'regresar'],
  'Menú': ['menu', 'settings', 'ajustes'],
  'Volumen +': ['vol+', 'v+', 'subirvolumen', 'volumenmas', 'volup'],
  'Volumen −': ['vol-', 'v-', 'bajarvolumen', 'volumenmenos', 'voldown'],
  'Canal +': ['ch+', 'c+', 'subircanal', 'siguiente', 'p+'],
  'Canal −': ['ch-', 'c-', 'bajarcanal', 'anterior', 'p-'],
  'Reproducir': ['play', 'pausa', 'play/pausa', 'play/pause', 'pause'],
};
String roleFor(String name) {
  String clean(String s) => plain(s).replaceAll('−', '-').replaceAll(' ', '');
  final v = clean(name);
  for (final entry in _aliases.entries) {
    if (clean(entry.key) == v || entry.value.contains(v)) return entry.key;
  }
  return name;
}

class Handset extends StatelessWidget {
  const Handset({
    super.key,
    required this.remote,
    required this.onTap,
    required this.onHold,
    required this.onLearn,
    required this.onWidget,
    required this.onEdit,
    required this.onSource,
    required this.source,
    required this.sending,
    required this.connected,
    this.editing = false,
  });
  final Obj remote;
  final void Function(Obj) onTap, onHold;
  final void Function(String) onLearn;
  final VoidCallback onWidget, onEdit, onSource;
  final String source;
  final bool sending, connected, editing;

  @override
  Widget build(BuildContext context) {
    final buttons = (remote['buttons'] as List).cast<Obj>();
    final kind = displayType(remote);
    final tv = kind == 'Televisión', gate = kind == 'Portón';
    final template = kind == 'Botonera' ? rfSlots(remote) : const <String>[];
    final rfNames = {for (final name in template) plain(name): name};
    final slots = <String, Obj>{};
    final others = <Obj>[];
    for (final b in buttons) {
      final role = tv
          ? roleFor(b['name'])
          : b['rf'] == true
          ? rfNames[plain(b['name'])]
          : null;
      if (role != null &&
          (!tv || _aliases.containsKey(role)) &&
          !slots.containsKey(role)) {
        slots[role] = b;
      } else {
        others.add(b);
      }
    }

    Widget press(
      String role,
      Widget face, {
      Obj? button,
      Color color = _keys,
      double curve = 64,
      bool inset = false,
    }) {
      final b = button ?? slots[role];
      final label = b?['name'] as String? ?? role;
      void edit() {
        HapticFeedback.selectionClick();
        if (b == null) {
          onLearn(role);
        } else {
          onHold(b);
        }
      }

      return _Switch(
        learned: b != null,
        enabled: !sending,
        activeEdit: editing && b != null,
        label: b == null
            ? 'Aprender $role'
            : editing
            ? 'Editar $label'
            : label,
        onTap: b != null && !editing ? () => onTap(b) : edit,
        onHold: b == null ? null : edit,
        color: color,
        inset: inset,
        curve: curve,
        child: face,
      );
    }

    Widget key(
      String role,
      IconData icon, {
      double width = 56,
      double height = 52,
      Color color = _keys,
      bool inset = false,
      double size = 24,
    }) {
      return SizedBox(
        width: width,
        height: height,
        child: press(
          role,
          Icon(icon, size: size),
          color: color,
          inset: inset,
        ),
      );
    }

    Widget rocker(bool volume) {
      return DecoratedBox(
        decoration: _socket(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            key(
              volume ? 'Volumen +' : 'Canal +',
              volume ? Icons.add_rounded : Icons.keyboard_arrow_up_rounded,
              inset: true,
              width: 62,
              height: 49,
              size: 28,
            ),
            Text(
              volume ? 'VOL' : 'CH',
              style: const TextStyle(
                fontSize: 10.5,
                color: Color(0xffb3c4cb),
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
                height: 1.3,
              ),
            ),
            key(
              volume ? 'Volumen −' : 'Canal −',
              volume ? Icons.remove_rounded : Icons.keyboard_arrow_down_rounded,
              inset: true,
              width: 62,
              height: 49,
              size: 28,
            ),
          ],
        ),
      );
    }

    Widget dpad() {
      return DecoratedBox(
        decoration: _socket(128),
        child: CustomPaint(
          painter: const _Ring(),
          child: SizedBox.square(
            dimension: 188,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Align(
                  alignment: Alignment.topCenter,
                  child: key(
                    'Arriba',
                    Icons.keyboard_arrow_up_rounded,
                    inset: true,
                    width: 80,
                    height: 54,
                    size: 32,
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: key(
                    'Abajo',
                    Icons.keyboard_arrow_down_rounded,
                    inset: true,
                    width: 80,
                    height: 54,
                    size: 32,
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: key(
                    'Izquierda',
                    Icons.keyboard_arrow_left_rounded,
                    inset: true,
                    width: 54,
                    height: 80,
                    size: 32,
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: key(
                    'Derecha',
                    Icons.keyboard_arrow_right_rounded,
                    inset: true,
                    width: 54,
                    height: 80,
                    size: 32,
                  ),
                ),
                SizedBox.square(
                  dimension: 76,
                  child: press(
                    'OK',
                    const Text(
                      'OK',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    color: _mint,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget mainKey(Obj? b) {
      final title = b?['name'] ?? 'Aprender';
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0x244fbda8), width: 1.3),
          ),
          child: Padding(
            padding: const EdgeInsets.all(11),
            child: SizedBox.square(
              dimension: 182,
              child: press(
                'Accionar',
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (gate)
                      CustomPaint(
                        painter: _Garage(b == null ? _dim : _ink),
                        size: const Size(70, 56),
                      )
                    else
                      const Icon(Icons.power_settings_new_rounded, size: 48),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 15),
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 18,
                          height: 1.17,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.4,
                        ),
                      ),
                    ),
                  ],
                ),
                button: b,
                color: _mint,
                curve: 100,
              ),
            ),
          ),
        ),
      );
    }

    Widget rfPad() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(3, 4, 3, 10),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 4,
              children: [
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.sensors_rounded, color: _mint, size: 18),
                    SizedBox(width: 6),
                    Text(
                      'L20 · RF',
                      style: TextStyle(
                        color: _mint,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                Text(
                  '${slots.length} de ${template.length} ${template.length == 1 ? "tecla" : "teclas"}',
                  style: const TextStyle(
                    color: Color(0xffc1d1d9),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          LinearProgressIndicator(
            value: slots.length / template.length,
            borderRadius: BorderRadius.circular(4),
            color: _mint,
            backgroundColor: _deep,
            semanticsLabel: 'Teclas aprendidas',
          ),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, c) {
              final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
              final columns = c.maxWidth < 224 || largeText ? 1 : 2;
              return Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 12,
                children: [
                  for (final name in template)
                    SizedBox(
                      width: (c.maxWidth - 10 * (columns - 1)) / columns,
                      child: press(
                        name,
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 11,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                slots.containsKey(name)
                                    ? Icons.sensors_rounded
                                    : Icons.add_rounded,
                                color: slots.containsKey(name)
                                    ? _mint
                                    : const Color(0xffb6cbda),
                                size: 22,
                              ),
                              const SizedBox(height: 5),
                              Text(
                                slots[name]?['name'] ?? name,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  height: 1.25,
                                ),
                              ),
                            ],
                          ),
                        ),
                        curve: 18,
                      ),
                    ),
                ],
              );
            },
          ),
          if (others.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 22, bottom: 8),
              child: Text(
                'Otras teclas',
                style: TextStyle(
                  color: Color(0xffc1d1d9),
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          else
            const SizedBox(height: 10),
        ],
      );
    }

    final ir = buttons.any((b) => b['rf'] == false);
    final action = (template.isEmpty && !tv && (others.length <= 1 || gate))
        ? mainKey(others.isEmpty ? null : others.removeAt(0))
        : null;
    final tvKeys = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            key(
              'Encendido',
              Icons.power_settings_new_rounded,
              color: _coral,
              width: 54,
              height: 54,
              size: 26,
            ),
            key('Entrada', Icons.input_rounded, width: 54, height: 54),
            key('Silencio', Icons.volume_off_rounded, width: 54, height: 54),
          ],
        ),
        const SizedBox(height: 15),
        dpad(),
        const SizedBox(height: 15),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            key('Atrás', Icons.arrow_back_rounded, width: 58),
            key('Inicio', Icons.home_outlined, width: 58, size: 26),
            key('Menú', Icons.menu_rounded, width: 58),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            rocker(true),
            key(
              'Reproducir',
              Icons.play_arrow_rounded,
              width: 62,
              height: 62,
              size: 32,
              color: _mint,
            ),
            rocker(false),
          ],
        ),
      ],
    );
    final additional = _ExtraKeys(
      labels: others,
      television: tv,
      render: (b) => press(
        b['name'],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Text(
            b['name'],
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          ),
        ),
        button: b,
        curve: 18,
      ),
    );
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: tv ? 334 : 362),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xff223743), _ink, Color(0xff13252f)],
            ),
            borderRadius: BorderRadius.circular(40),
            border: Border.all(color: const Color(0xff253e49), width: 1.25),
            boxShadow: const [
              BoxShadow(color: Color(0xff0e1c24), offset: Offset(0, 3)),
              BoxShadow(
                color: Color(0x2014252d),
                offset: Offset(0, 11),
                blurRadius: 18,
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Indicator(
                  sending: sending,
                  connected: connected,
                  editing: editing,
                ),
                const SizedBox(height: 12),
                if (tv && others.length >= 8)
                  _TvFaces(front: tvKeys, extra: additional, enabled: !sending)
                else if (tv)
                  tvKeys,
                ?action,
                if (template.isNotEmpty) rfPad(),
                if (others.isNotEmpty && (!tv || others.length < 8))
                  Padding(
                    padding: EdgeInsets.only(
                      top: tv || gate ? 16 : 4,
                      bottom: 4,
                    ),
                    child: additional,
                  ),
                const SizedBox(height: 7),
                if (ir)
                  TextButton(
                    onPressed: sending ? null : onSource,
                    style: TextButton.styleFrom(
                      foregroundColor: _mint,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      minimumSize: const Size(48, 48),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.settings_remote_outlined, size: 18),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            source,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 2,
                            textAlign: TextAlign.center,
                          ),
                        ),
                        const SizedBox(width: 3),
                        const Icon(Icons.expand_more_rounded, size: 18),
                      ],
                    ),
                  )
                else if (buttons.isNotEmpty && template.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 14),
                    child: Text(
                      buttons.length == 1
                          ? 'L20   ·   RF ×${buttons.first["times"]}'
                          : 'L20   ·   RF',
                      style: const TextStyle(
                        color: Color(0xffb8c9ce),
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

BoxDecoration _socket(double radius) => BoxDecoration(
  borderRadius: BorderRadius.circular(radius),
  gradient: const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xff324956), Color(0xff233944)],
  ),
  border: Border.all(color: const Color(0xff405661)),
  boxShadow: const [
    BoxShadow(color: _deep, spreadRadius: 2, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x52000000), blurRadius: 4, offset: Offset(0, 4)),
  ],
);

class _Indicator extends StatelessWidget {
  const _Indicator({
    required this.sending,
    required this.connected,
    required this.editing,
  });
  final bool sending, connected, editing;
  @override
  Widget build(BuildContext context) {
    final tone = editing
        ? const Color(0xfff7ca75)
        : (sending || connected)
        ? _mint
        : const Color(0xff7b8a94);
    return Semantics(
      label: sending
          ? 'Enviando'
          : editing
          ? 'Editando'
          : connected
          ? 'Transmisor disponible'
          : 'Sin conexión verificada',
      liveRegion: sending,
      child: Container(
        width: 62,
        height: 7,
        padding: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          color: _deep,
          borderRadius: BorderRadius.circular(6),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: sending
              ? LinearProgressIndicator(
                  color: tone,
                  backgroundColor: _deep,
                  value: MediaQuery.disableAnimationsOf(context) ? 1 : null,
                )
              : Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tone,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: const SizedBox(width: 21, height: 4),
                  ),
                ),
        ),
      ),
    );
  }
}

/// Physical keys depress on touch. An empty socket is recessed and muted.
class _Switch extends StatefulWidget {
  const _Switch({
    required this.label,
    required this.learned,
    required this.enabled,
    required this.activeEdit,
    required this.onTap,
    required this.onHold,
    required this.color,
    required this.inset,
    required this.curve,
    required this.child,
  });
  final String label;
  final bool learned, enabled, activeEdit, inset;
  final Color color;
  final double curve;
  final VoidCallback onTap;
  final VoidCallback? onHold;
  final Widget child;
  @override
  State<_Switch> createState() => _SwitchState();
}

class _SwitchState extends State<_Switch> {
  bool pressed = false;
  @override
  Widget build(BuildContext context) {
    final filled = widget.learned || widget.inset;
    final edge = BorderRadius.circular(widget.curve);
    final special = widget.color != _keys;
    final enabled = widget.enabled;
    final surface = widget.learned ? widget.color : _deep;
    final fg = widget.learned
        ? (special ? _ink : const Color(0xfff5fcff))
        : widget.color == _coral
        ? _coral
        : _dim;
    final voidTap = enabled ? widget.onTap : null;
    final voidHold = enabled ? widget.onHold : null;
    final edgeColor = widget.activeEdit
        ? _mint
        : widget.inset
        ? Colors.transparent
        : widget.learned
        ? Colors.white.withValues(alpha: special ? 0.34 : .16)
        : const Color(0xff354c57);
    return Semantics(
      label: widget.label,
      button: true,
      enabled: enabled,
      onTap: voidTap,
      onLongPress: voidHold,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: Duration(
          milliseconds: MediaQuery.disableAnimationsOf(context)
              ? 0
              : pressed
              ? 40
              : 110,
        ),
        transform: Matrix4.translationValues(0, pressed ? 1.8 : 0, 0),
        constraints: const BoxConstraints(minHeight: 50, minWidth: 48),
        decoration: BoxDecoration(
          color: widget.inset
              ? (pressed ? const Color(0x2290f0d1) : Colors.transparent)
              : null,
          gradient: widget.inset
              ? null
              : LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.lerp(
                      surface,
                      Colors.white,
                      pressed
                          ? 0.015
                          : widget.learned
                          ? 0.06
                          : .01,
                    )!,
                    Color.lerp(surface, Colors.black, pressed ? 0.18 : .05)!,
                  ],
                ),
          borderRadius: edge,
          border: Border.all(
            color: edgeColor,
            width: widget.activeEdit ? 1.6 : 1,
          ),
          boxShadow: widget.inset || !filled || pressed
              ? const []
              : const [
                  BoxShadow(
                    color: Color(0xff0a1820),
                    offset: Offset(0, 3),
                    spreadRadius: .25,
                  ),
                  BoxShadow(
                    color: Color(0x41000000),
                    blurRadius: 5,
                    offset: Offset(0, 4),
                  ),
                ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: voidTap,
            onLongPress: voidHold,
            enableFeedback: false,
            onHighlightChanged: (value) {
              if (mounted) setState(() => pressed = value);
            },
            borderRadius: edge,
            splashColor: Colors.white.withValues(alpha: .15),
            highlightColor: widget.inset
                ? _mint.withValues(alpha: .11)
                : Colors.transparent,
            child: Center(
              child: IconTheme.merge(
                data: IconThemeData(
                  color: widget.learned && widget.inset ? _mint : fg,
                ),
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: fg),
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Ring extends CustomPainter {
  const _Ring();
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final pen = Paint()
      ..color = const Color(0xff162a35)
      ..strokeWidth = 1.35;
    for (int i = 0; i < 4; i++) {
      final rad = math.pi * (i + .5) / 2;
      final ray = Offset(math.cos(rad), math.sin(rad));
      canvas.drawLine(c + ray * 42, c + ray * 89, pen);
    }
    canvas.drawCircle(c, 41, pen..color = _deep);
  }

  @override
  bool shouldRepaint(_Ring oldDelegate) => false;
}

class _Garage extends CustomPainter {
  const _Garage(this.ink);
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..strokeWidth = 3.1
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = ink;
    final roof = Path()
      ..moveTo(3, 20)
      ..lineTo(35, 3)
      ..lineTo(67, 20);
    final frame = Path()
      ..moveTo(9, 18)
      ..lineTo(9, 53)
      ..lineTo(17, 53)
      ..lineTo(17, 22)
      ..lineTo(53, 22)
      ..lineTo(53, 53)
      ..lineTo(61, 53)
      ..lineTo(61, 18);
    canvas.drawPath(roof, stroke);
    canvas.drawPath(frame, stroke);
    for (final y in <double>[29, 36, 43]) {
      canvas.drawLine(Offset(18, y), Offset(52, y), stroke..strokeWidth = 2.6);
    }
    canvas.drawLine(
      const Offset(31, 49),
      const Offset(39, 49),
      stroke..strokeWidth = 3.4,
    );
  }

  @override
  bool shouldRepaint(_Garage oldDelegate) => ink != oldDelegate.ink;
}

class _TvFaces extends StatefulWidget {
  const _TvFaces({
    required this.front,
    required this.extra,
    required this.enabled,
  });
  final Widget front, extra;
  final bool enabled;
  @override
  State<_TvFaces> createState() => _TvFacesState();
}

class _TvFacesState extends State<_TvFaces> {
  bool pad = false;
  @override
  Widget build(BuildContext context) {
    Widget tab(bool keyboard, String title) => Expanded(
      child: Semantics(
        selected: keyboard == pad,
        child: TextButton(
          style: TextButton.styleFrom(
            textStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            foregroundColor: keyboard == pad ? _ink : Colors.white,
            backgroundColor: keyboard == pad ? _mint : Colors.transparent,
            minimumSize: const Size(44, 48),
          ),
          onPressed: !widget.enabled
              ? null
              : () => setState(() => pad = keyboard),
          child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: _deep,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Row(children: [tab(false, 'Mando'), tab(true, 'Teclado')]),
          ),
        ),
        const SizedBox(height: 14),
        if (pad) widget.extra else widget.front,
      ],
    );
  }
}

class _ExtraKeys extends StatefulWidget {
  const _ExtraKeys({
    required this.labels,
    required this.television,
    required this.render,
  });
  final List<Obj> labels;
  final bool television;
  final Widget Function(Obj) render;
  @override
  State<_ExtraKeys> createState() => _ExtraKeysState();
}

class _ExtraKeysState extends State<_ExtraKeys> {
  final search = TextEditingController();
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = plain(search.text);
    final visible = widget.labels
        .where((b) => plain(b['name']).contains(q))
        .toList();
    final digits = <int, Obj>{};
    if (widget.television && q.isEmpty) {
      for (final b in visible) {
        final n = int.tryParse(b['name']);
        if (n != null && n >= 0 && n <= 9 && b['name'] == n.toString()) {
          digits[n] = b;
        }
      }
      if (digits.length == 10) {
        visible.removeWhere(digits.containsValue);
      } else {
        digits.clear();
      }
    }
    return LayoutBuilder(
      builder: (context, c) {
        final n = c.maxWidth < 220 ? 1 : 2;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.labels.length >= 10) ...[
              TextField(
                controller: search,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(color: Colors.white, fontSize: 14),
                cursorColor: _mint,
                textInputAction: TextInputAction.search,
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: 'Buscar tecla',
                  hintStyle: const TextStyle(color: Color(0xffbecfd5)),
                  prefixIcon: const Icon(Icons.search_rounded, color: _mint),
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Limpiar',
                          onPressed: () => setState(search.clear),
                          icon: const Icon(Icons.close, color: _mint),
                        ),
                  fillColor: _deep,
                  filled: true,
                  enabledBorder: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(18)),
                    borderSide: BorderSide(color: _keys),
                  ),
                  focusedBorder: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(18)),
                    borderSide: BorderSide(color: _mint),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (digits.isNotEmpty) ...[
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 12,
                children: [
                  for (int i = 1; i <= 10; i++)
                    SizedBox(
                      width: (c.maxWidth - 20) / 3,
                      child: widget.render(digits[i % 10]!),
                    ),
                ],
              ),
              if (visible.isNotEmpty) const Divider(height: 30, color: _keys),
            ],
            if (visible.isEmpty && digits.isEmpty)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'Sin coincidencias',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            Wrap(
              spacing: 10,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                for (final b in visible)
                  SizedBox(
                    width: (c.maxWidth - 10 * (n - 1)) / n,
                    child: widget.render(b),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
