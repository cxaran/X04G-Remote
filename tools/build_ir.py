"""Offline IR catalog compiler for X04G Remote, Python 3.10+, no dependencies.

From work/app: python tools/build_ir.py
Use --inputs and --output to select different paths. Input ZIPs are read as data
only. No archives are extracted. The NDJSON contains IR profiles, never RF.

OpenInfrared snapshot 31929ce275a9addc79d13ef3ca559974ff89e4ec (GPL-2.0)
SmartIR snapshot 3dca407e3c475b57c02c08b97ae521a4ef0bbf43 (MIT)
Format references:
https://www.harctoolbox.org/wholesite.html
https://github.com/mjg59/python-broadlink/blob/master/protocol.md
https://github.com/mjg59/python-broadlink/blob/master/broadlink/remote.py
https://tx.ibroadlink.com/public/appsdk_en/appsdk_07/
"""
from __future__ import annotations

import argparse
from base64 import b64decode, b64encode
from collections import Counter
import json
from pathlib import Path, PurePosixPath
import re
import struct
import unicodedata
from zipfile import ZipFile

DEFAULT_ROOT = Path(__file__).resolve().parents[2]
MAX_JSON = 4_000_000
# An IR packet marked 0x26 does not contain a carrier field. Only the Broadlink
# default is known for these data. A packet with an explicit carrier overrides it.
BROADLINK_NOMINAL_HZ = 38_000
PRONTO_PERIOD_US = 0.241246
TICK_US = 32.84

OPEN_CATEGORIES = {
    'TV': 'Televisión', 'Climate Control': 'Climatización',
    'AV Receiver': 'Audio', 'Audio System': 'Audio', 'Whole Home Audio': 'Audio',
    'Karaoke': 'Audio', 'Home Theater': 'Audio', 'Tuner': 'Audio',
    'CD': 'Audio', 'Subwoofer': 'Audio', 'Soundbar': 'Barra de sonido',
    'Lighting': 'Iluminación', 'Game Console': 'Consola', 'Projector': 'Proyector',
    'Cable Box': 'Decodificador', 'Media Player': 'Reproductor', 'DVD': 'Reproductor',
    'VCR': 'Reproductor', 'Blu-ray': 'Reproductor', 'Laser Disc': 'Reproductor',
    'iPod': 'Reproductor', 'Other': 'Otros', 'Video Scaler': 'Otros', 'Switcher': 'Otros',
}
SMART_CATEGORIES = {
    'climate': 'Aire acondicionado', 'fan': 'Ventilador',
    'light': 'Iluminación', 'media_player': 'Reproductor',
}
# Filter at both device and key level, including examples with underscores.
ACCESS = re.compile(
    r'\b(?:garage|gate|gates|alarm|entry|door|garageopener|lock|unlock|'
    r'doorbell|shutter|siren|security|accesscontrol|keypad|incendiary|weapon|'
    r'gun|pistol|rifle|bomb|grenade|laserpointer|porton|garaje|cerradura)\b', re.I)
SERVICE = re.compile(
    r'factory|service|servicemenu|instop|ezadjust|eeprom|eprom|formatdisk|'
    r'rootaccess|reset|debug|password|unlock|initmode|diagnostic|diagnose|'
    r'calibrat|calibracion|firmware|hardreboot|instar[t]|hotelmode|'
    r'purge|wipe|shippingmode|allclear|erase|test(?!ed)|memoryclear|'
    r'facmode|manufacturermode|storemode|testmode|maintenance|servicio|fabrica|'
    r'masterclear|desbloque|restablec|keylock|childlock|autoprogram|format|'
    r'factorydefault|delete|restoredefault|reboot|alarm[0-9]|volumemax|maximumvolume')
BAD_CHARS = re.compile(r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]')
WORD = re.compile(r'^[0-9a-fA-F]{4}$')
CLEAN = re.compile(r'[^a-z0-9+−-]+')
ALIAS = {
    'Encendido': 'power|power toggle|on/off|on off|toggle power|standby|power on/off|power key|stby',
    'Encender': 'power on|on|switch on|discrete on|turn on',
    'Apagar': 'power off|off|switch off|discrete off|turn off',
    'Entrada': 'source|source select|input|input select|av input|tv/video|tv av|av|sources',
    'Silencio': 'mute|muting|sound mute|vol mute|mute toggle|volume mute',
    'Arriba': 'up|cursor up|arrow up|up arrow|nav up|direction up|key up|dpad up',
    'Abajo': 'down|cursor down|arrow down|down arrow|nav down|direction down|key down|dpad down',
    'Izquierda': 'left|cursor left|arrow left|left arrow|nav left|direction left|key left|dpad left',
    'Derecha': 'right|cursor right|arrow right|right arrow|nav right|direction right|key right|dpad right',
    'OK': 'enter|ok|select|center|cursor enter|cursor ok|confirm|dpad center',
    'Inicio': 'home|main home|home menu|smart home|smart hub',
    'Atrás': 'return|back|go back|last menu|previous menu',
    'Menú': 'menu|main menu|osd menu|menu toggle|options menu',
    'Volumen +': 'vol+|vol up|volume up|volume +|v+|vol plus|audio up|volume plus',
    'Volumen −': 'vol-|vol dn|vol down|volume down|volume dn|volume -|v-|vol minus|audio down|volume minus',
    'Canal +': 'ch+|ch up|channel up|channel +|p+|next channel|ch next|channel next|program +|pr+|prog+',
    'Canal −': 'ch-|ch dn|ch down|channel dn|channel down|channel -|p-|previous channel|ch prev|channel prev|program -|pr-|prog-',
    'Reproducir': 'play|play pause|play/pause|playpause|play toggle',
    'Pausa': 'pause|pause step', 'Detener': 'stop', 'Salir': 'exit|esc',
    'Adelantar': 'fastforward|forward|ffwd|fwd|ff|fastfwd', 'Rebobinar': 'rewind|rew',
    'Grabar': 'record|rec', 'Anterior': 'previous|prev|prev track|skip back|skip-',
    'Siguiente': 'next|next track|skip forward|skip+', 'Subtítulos': 'subtitle|subtitles|sub title|closed caption|cc',
    'Información': 'info|details|display|information', 'Guía': 'guide|epg|program guide',
    'Ajustes': 'setup|settings|options|configuration', 'Temporizador': 'timer|time',
    'Suspensión': 'sleep|sleep timer', 'Favoritos': 'favorites|favourites|fav',
    'Rojo': 'red', 'Azul': 'blue', 'Verde': 'green', 'Amarillo': 'yellow',
    'Brillo +': 'brighten|brightness+|brightness up|bright up', 'Brillo −': 'dim|brightness-|brightness down|bright down',
    'Oscilar': 'oscillate|swing', 'Giro inverso': 'reverse', 'Modo': 'mode',
    'Velocidad': 'speed', 'Noche': 'night', 'Más frío': 'colder', 'Más cálido': 'warmer',
    'Repetir': 'again|repeat', 'Lista': 'list', 'Cancelar': 'cancel', 'Expulsar': 'eject|ejectcd',
    'Abrir': 'open', 'Cerrar': 'close', 'Ángulo': 'angle', 'Texto': 'text', 'Cámara lenta': 'slow',
    'Título': 'title', 'Sonido': 'sound', 'Imagen': 'picture', 'Idioma': 'language', 'Borrar': 'clear',
    'Canal anterior': 'last channel|recall|ch recall|channel recall',
}
CORE = {name: n for n, name in enumerate(ALIAS)}


def token(s):
    return CLEAN.sub('', str(s).lower().replace('−', '-'))


NAMES = {token(item): label for label, synonyms in ALIAS.items()
         for item in synonyms.split('|')}
SPEEDS = {
    'auto': 'auto', 'low': 'baja', 'high': 'alta', 'mid': 'media', 'med': 'media',
    'medium': 'media', 'quiet': 'silencioso', 'silent': 'silencioso', 'middle': 'media',
    'lowest': 'mínima', 'highest': 'máxima', 'min': 'mínima', 'max': 'máxima',
    'mediumlow': 'media baja', 'lowmedium': 'media baja', 'mediumhigh': 'media alta',
    'night': 'noche', 'powerful': 'potente', 'breeze': 'brisa', 'sleep': 'reposo',
    'level1': '1', 'level2': '2', 'level3': '3', 'level4': '4', 'level5': '5',
}
MODES = {'heat': 'Calor', 'cool': 'Frío', 'heat_cool': 'Frío/calor', 'auto': 'Auto',
         'dry': 'Secado', 'fan_only': 'Ventilación', 'fan': 'Ventilación', 'ai': 'IA'}
SWINGS = {'swing': 'oscilar', 'on': 'oscilar', 'off': 'sin giro', 'stop': 'sin giro',
          'top': 'arriba', 'bottom': 'abajo', 'both': 'ambos', 'static': 'fijo',
          'fixed': 'fijo', 'high': 'alto', 'low': 'bajo', 'mid': 'medio'}


def clean(s):
    return ' '.join(BAD_CHARS.sub(' ', str(s)).replace('_', ' ').split()).strip()


def limited(s, maximum=60):
    # Dart's String.length is measured in UTF-16 code units.
    return clean(s).encode('utf-16le')[:maximum * 2].decode('utf-16le', 'ignore').strip()


def excluded(s):
    s = unicodedata.normalize('NFKD', s).encode('ascii', 'ignore').decode()
    s = re.sub('[^A-Za-z0-9]+', ' ', s)
    return bool(ACCESS.search(s) or SERVICE.search(token(s)))


def translate(s):
    s = clean(s)
    t = token(s)
    if t in NAMES:
        return NAMES[t]
    match = re.fullmatch(r'(?:digit|button|num|number|channel|key)([0-9])', t)
    if match:
        return match[1]
    return s.title() if s.isupper() and len(s) > 5 and s.isalpha() else s


def smart_title(kind, path):
    root = path[0].lower()
    if root == 'sources' or len(path) == 1:
        return translate(path[-1])
    if kind == 'climate' and root in MODES:
        mode, *pieces = path
        parts = [MODES[root]]
        if pieces and re.fullmatch(r'\d+(?:\.\d+)?', pieces[-1]) and len(pieces) >= 2:
            # Some profiles use Fahrenheit. Do not silently label those as °C.
            parts.append(pieces.pop() + '°')
        if pieces:
            v = clean(pieces.pop(0)).lower()
            parts.append('vent. ' + SPEEDS.get(token(v), v))
        parts.extend(SWINGS.get(v.lower(), clean(v)) for v in pieces)
        return ' · '.join(parts)
    if kind == 'fan' and root in ('default', 'forward', 'reverse'):
        v = clean(path[-1]).lower()
        suffix = ' · inverso' if root == 'reverse' else ''
        return 'Velocidad ' + SPEEDS.get(token(v), v) + suffix
    return ' · '.join(translate(k) for k in path)


def encode_us(timings, hz):
    """X04G IR data is an unprefixed Base64 little-endian uint16 vector."""
    if not 20000 <= hz <= 60000 or not 6 <= len(timings) <= 4096 or len(timings) % 2:
        raise ValueError('dimensions')
    # The final space follows the last burst, with no further signal to schedule.
    # Keep the longest representable terminal silence. Never clip internal gaps.
    timings[-1] = min(65535, timings[-1])
    if min(timings) < 20 or max(timings) > 65535 or sum(timings) >= 2000000:
        raise ValueError('timing')
    return hz, b64encode(struct.pack(f'<{len(timings)}H', *timings)).decode('ascii')


def pronto(command):
    """Learned modulated Pronto 0000. Use a single press, not a held repeat."""
    if not isinstance(command, str) or len(command) > 48000:
        raise ValueError('bad_pronto')
    parts = command.split()
    if not 10 <= len(parts) <= 8196 or parts[0] != '0000' or not all(map(WORD.fullmatch, parts)):
        raise ValueError('pronto_format')
    _, divisor, initial, repeat = [int(x, 16) for x in parts[:4]]
    if not divisor or len(parts) != 4 + (initial + repeat) * 2:
        raise ValueError('pronto_length')
    period = PRONTO_PERIOD_US * divisor
    hz = round(1_000_000 / period)
    sequence = [round(int(word, 16) * period) for word in parts[4:4 + 2 * (initial or repeat)]]
    return encode_us(sequence, hz)


def broadlink(command, carrier=BROADLINK_NOMINAL_HZ):
    if not isinstance(command, str) or len(command) > 32768:
        raise ValueError('bad_broadlink')
    encoded = command.strip().rstrip('=')
    try:
        packet = b64decode(encoded + '=' * (-len(encoded) % 4), validate=True)
    except ValueError:
        raise ValueError('base64') from None
    if len(packet) < 10 or packet[0] != 0x26:
        raise ValueError('not_broadlink_ir')
    repeat = packet[1]
    size = int.from_bytes(packet[2:4], 'little')
    end = 4 + size
    if end > len(packet) or repeat > 5 or size > 4096 * 3:
        raise ValueError('broadlink_length')
    tail = packet[end:]
    # A few exports leave the marker outside the specified length. Only accept
    # it as the missing two bytes of the last extended 00 0d 05 space.
    if tail.startswith(b'\r\x05') and not any(tail[2:]) and packet[end-1] == 0:
        end += 2
    elif any(tail):
        raise ValueError('unrecognized_tail')
    seq = []
    idx = 4
    while idx < end:
        ticks = packet[idx]
        idx += 1
        if ticks == 0:
            if idx + 2 > end:
                raise ValueError('truncated_tick')
            ticks = int.from_bytes(packet[idx:idx + 2], 'big')
            idx += 2
        seq.append(round(ticks * TICK_US))
    if len(seq) < 6 or len(seq) % 2:
        raise ValueError('broadlink_dimensions')
    return encode_us(seq * (1 + repeat), int(carrier))

def walk(obj, path=()):
    if isinstance(obj, dict) and len(path) < 6:
        for key, val in obj.items():
            if isinstance(key, str) and not key.startswith(('$', '_')) and not excluded(key):
                yield from walk(val, path + (key,))
    elif isinstance(obj, str) and path:
        yield path, obj


def names_and_codes(doc, parts, source):
    if source == 'SmartIR':
        kind = parts[1]
        is_pronto = doc.get('commandsEncoding') == 'Pronto'
        for path, payload in walk(doc.get('commands')):
            yield smart_title(kind, path), payload, is_pronto
    else:
        for key, val in doc.items():
            if key and not excluded(key):
                yield translate(key), val, True


def infer_category(initial, brand, model):
    if initial in ('Climatización', 'Otros', 'Audio', 'Reproductor'):
        name = (brand + ' ' + model).lower()
        if initial == 'Otros' and re.search(r'\b(?:television|tv|smarttv|hdtv|lcdtv)\b', name):
            return 'Televisión'
        if re.search(r'\b(?:fan|ventilator|towerfan)\b', name):
            return 'Ventilador'
        if initial in ('Climatización', 'Otros') and re.search(
                r'(?:^|\s)(?:ac|aircon|air conditioner|a/c)(?=\s|$|-\d)', name):
            return 'Aire acondicionado'
        if re.search(r'\b(?:soundbar|sound bar)\b', name):
            return 'Barra de sonido'
    return initial


def metadata(doc, parts, origin):
    if origin == 'OpenInfrared':
        if len(parts) < 3 or parts[0].strip() not in OPEN_CATEGORIES:
            return None
        cat = OPEN_CATEGORIES[parts[0].strip()]
        brand = clean(parts[-2])
        model = clean(PurePosixPath(parts[-1]).stem)
        if model.lower().startswith(brand.lower() + ' '):
            model = model[len(brand):].strip()
        if brand.islower():
            brand = brand.title() if len(brand) > 3 else brand.upper()
    else:
        if len(parts) != 3 or parts[0] != 'codes' or parts[1] not in SMART_CATEGORIES:
            return None
        if doc.get('supportedController') != 'Broadlink' or doc.get('commandsEncoding') not in ('Base64', 'Pronto'):
            return None
        cat = SMART_CATEGORIES[parts[1]]
        brand = clean(doc.get('manufacturer', ''))
        models = doc.get('supportedModels')
        if isinstance(models, str):
            models = [models]
        if not isinstance(models, list):
            return None
        model = ' / '.join(dict.fromkeys(clean(m) for m in models if isinstance(m, str)
                                            and clean(m).lower() not in ('unknown', 'none', 'n/a', '')))
        model = model.replace('tested; remote ', 'mando ')
        if not model:
            model = 'Serie ' + PurePosixPath(parts[-1]).stem
    if not brand or not model or excluded(brand + ' ' + model):
        return None
    return limited(brand, 80), limited(model, 250), infer_category(cat, brand, model)


def sort_key(name):
    if name in CORE:
        return CORE[name], 0
    if name.isdecimal() and len(name) < 3:
        return 140, int(name)
    match = re.match(r'(Frío|Calor|Auto|Frío/calor|Ventilación|Secado|IA) · (\d+(?:\.\d+)?)°', name)
    if match:
        mode, temp = match.groups()
        temperature = float(temp)
        if temperature > 48:
            temperature = (temperature - 32) / 1.8
        rank = ('Frío', 'Calor', 'Auto', 'Frío/calor', 'Ventilación', 'Secado', 'IA').index(mode)
        return (150, 'vent. auto' not in name, rank, abs(temperature - 24), temperature, name)
    return 200, 0


def profile(doc, parts, origin, ref, stats):
    data = metadata(doc, parts, origin)
    if not data:
        stats['unknown_format_or_excluded'] += 1
        return None
    brand, model, category = data
    if origin == 'OpenInfrared' and (
        len(doc) > 512 or
        (len(doc) >= 128 and all(re.fullmatch('[a-fA-F0-9]{1,4}', k) for k in doc))
    ):
        # Unlabeled sweeps and enumerations of protocol addresses aren't remotes.
        stats['no_remote'] += 1
        return None
    rows = []
    for title, command, is_pronto in names_and_codes(doc, parts, origin):
        title = limited(title)
        if not title or excluded(title):
            continue
        try:
            hz, code = pronto(command) if is_pronto else broadlink(command)
        except ValueError as err:
            stats[str(err)] += 1
            continue
        rows.append((title, hz, code))
    if not rows:
        stats['empty'] += 1
        return None
    names = set()
    signals = set()
    buttons = []
    for title, hz, code in sorted(rows, key=lambda row: sort_key(row[0])):
        if (hz, code) in signals:
            stats['same_button'] += 1
            continue
        signals.add((hz, code))
        label = title
        seq = 2
        while label.casefold() in names:
            label = limited(title, 52) + ' (' + str(seq) + ')'
            seq += 1
        names.add(label.casefold())
        buttons.append({'name': label, 'hz': hz, 'code': code})
    return {'brand': brand, 'model': model, 'category': category, 'origin': origin,
            'ref': ref, 'buttons': buttons}


def profiles(archive, origin, stats):
    with ZipFile(archive) as z:
        for info in z.infolist():
            if info.is_dir() or not info.filename.endswith('.json'):
                continue
            if not 4 <= info.file_size <= MAX_JSON:
                stats['size'] += 1
                continue
            parts = info.filename.split('/')[1:]
            if not parts or any(p in ('', '.', '..') for p in parts):
                continue
            try:
                data = json.loads(z.read(info))
                if not isinstance(data, dict):
                    stats['structure'] += 1
                    continue
                result = profile(data, parts, origin, info.filename, stats)
                if result:
                    yield result
            except (UnicodeError, ValueError, TypeError, RecursionError):
                stats['malformed_profile'] += 1


def build(inputs, output):
    tmp = output.with_suffix(output.suffix + '.part')
    with tmp.open('w', encoding='utf8', newline='\n') as stream:
        for origin, archive in [('OpenInfrared', 'openinfrared.zip'), ('SmartIR', 'smartHomeHub.zip')]:
            stats, cats = Counter(), Counter()
            for entry in profiles(inputs / archive, origin, stats):
                size = len(entry['buttons'])
                stream.write(json.dumps(entry, ensure_ascii=False, separators=(',', ':')) + '\n')
                stats['profiles'] += 1
                stats['buttons'] += size
                stats['max_buttons'] = max(stats['max_buttons'], size)
                cats[entry['category']] += 1
            print(origin, dict(stats), dict(cats), flush=True)
    tmp.replace(output)
    print(output.name, output.stat().st_size, 'bytes')


if __name__ == '__main__':
    p = argparse.ArgumentParser(description='Build local IR profiles without emitting signals.')
    p.add_argument('--inputs', type=Path, default=DEFAULT_ROOT / 'catalog-size')
    p.add_argument('--output', type=Path, default=DEFAULT_ROOT / 'ir_profiles.ndjson')
    args = p.parse_args()
    build(args.inputs, args.output)


