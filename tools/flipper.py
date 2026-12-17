"""Make the local Flipper-IRDB supplement. Never contacts a device or the web.

Run python tools/flipper.py from the app folder. Supply the exact ZIPs from
https://github.com/Lucaslhm/Flipper-IRDB at the commits OLD and NEW.
Only new domestic .ir files after the CC0 boundary are considered. The older
archive is a negative filter and is never a source of commands.

Signal references:
https://developer.flipper.net/flipperzero/doxygen/infrared_file_format.html
https://developer.flipper.net/flipperzero/doxygen/infrared_8h_source.html
https://github.com/flipperdevices/flipperzero-firmware/tree/dev/lib/infrared/encoder_decoder
See common/infrared_common_encoder.c, the NEC and Samsung encoder files
and their timing headers (infrared_protocol_nec_i.h and _samsung_i.h).
"""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path, PurePosixPath
import re
from zipfile import ZipFile

if __package__:
    from .build_ir import clean, limited, excluded, translate, encode_us, CORE
else:
    from build_ir import clean, limited, excluded, translate, encode_us, CORE

ROOT = Path(__file__).resolve().parents[2]
OLD = b'2319685f2cbf0cd3f809609622cade14d24fb819'
NEW = b'677dcea60a8bcfb4071062bbb6bf518768505628'
KINDS = {
    'TVs': 'Televisión', 'SoundBars': 'Barra de sonido',
    'Audio_and_Video_Receivers': 'Audio', 'Speakers': 'Audio',
    'CD_Players': 'Reproductor', 'DVD_Players': 'Reproductor',
    'Blu-Ray': 'Reproductor', 'Streaming_Devices': 'Reproductor',
    'DVB-T': 'Decodificador', 'TV_Tuner': 'Decodificador',
    'ACs': 'Aire acondicionado', 'Fans': 'Ventilador',
    'Projectors': 'Proyector', 'LED_Lighting': 'Iluminación',
    'Monitors': 'Otros', 'Multimedia': 'Reproductor',
    'Consoles': 'Consola', 'VCR': 'Reproductor',
}
BLOCK = re.compile(r'hotel|laser|hospital|medical|heater|fireplace|signage|'
                   r'factory|access|override|delete|pairing|learning|hidden|'
                   r'standbytest|programming|installer|strobe|^test$', re.I)
EXTRA = {'cool':'Frío','heat':'Calor','fan':'Ventilador','swing':'Oscilar',
         'dry':'Secado','low':'Baja','mid':'Media','high':'Alta','auto':'Auto',
         'slow':'Lenta','fast':'Rápida','speed':'Velocidad','light':'Luz',
         'white':'Blanco','orange':'Naranja','purple':'Violeta','pink':'Rosa'}


def title(raw):
    name = translate(raw)
    if name == clean(raw):
        name = ' '.join(EXTRA.get(w.casefold(), w) for w in name.split())
    return limited(name)


def allowed(name):
    return not excluded(name) and not BLOCK.search(re.sub('[^a-z0-9]', '', name.lower()))


def records(blob):
    text = blob.decode('utf-8-sig')
    lines = [line.strip() for line in text.splitlines()
             if line.strip() and not line.lstrip().startswith('#')]
    if lines[:2] != ['Filetype: IR signals file', 'Version: 1']:
        return
    current = {}
    for line in lines[2:]:
        k, sep, value = line.partition(':')
        k = k.strip().lower()
        if k == 'name':
            if current and 'invalid' not in current:
                yield current
            current = {}
        if not sep or not value.strip() or k in current:
            current['invalid'] = True
        else:
            current[k] = value.strip()
    if current and 'invalid' not in current:
        yield current


def legacy_signature(blob):
    """Ignore labels, comments, spacing and button order for renamed files."""
    items = []
    for line in blob.lower().splitlines():
        k, sep, value = line.partition(b':')
        if sep and k.strip() in (b'protocol', b'command', b'address', b'data'):
            items.append(k.strip()+b':'+b''.join(value.split()))
    return sha256(b'\n'.join(sorted(items))).digest()


def filename(path):
    return re.sub(r'[\W_]+', '', PurePosixPath(path).stem.casefold())


def u32(text):
    if not re.fullmatch(r'(?:[0-9a-fA-F]{2}\s+){3}[0-9a-fA-F]{2}', text):
        raise ValueError('invalid word')
    return int.from_bytes(bytes.fromhex(text), 'little')


def parsed(proto, address, command):
    # Use one press, with an unmodulated terminal pause after the stop mark.
    # No repeated keys. In Flipper NECext both fields are full 16-bit values.
    if proto == 'NECext' and 0 <= address < 65536 and 0 <= command < 65536:
        payload = address | (command << 16)
    elif proto in ('NEC','Samsung32') and 0 <= address < 256 and 0 <= command < 256:
        second = address if proto == 'Samsung32' else 255-address
        payload = int.from_bytes(bytes([address, second, command, 255-command]), 'little')
    else:
        raise ValueError('unsupported protocol or field width')
    samsung = proto == 'Samsung32'
    mark, long_space = (550,1650) if samsung else (560,1690)
    seq = [4500 if samsung else 9000,4500]
    for bit in range(32):
        seq.extend((mark, long_space if (payload >> bit) & 1 else mark))
    seq.append(mark)
    seq.append(46000 if samsung else 110000-sum(seq))
    return encode_us(seq,38000)


def convert(record):
    if record['type'] == 'parsed':
        return parsed(record['protocol'],u32(record['address']),u32(record['command']))
    if record['type'] != 'raw':
        raise ValueError('unsupported encoding')
    if not 0 < float(record['duty_cycle']) <= 1:
        raise ValueError('duty cycle')
    fields = record['data'].split()
    if len(fields) > 1024 or any(not v.isdecimal() for v in fields):
        raise ValueError('raw fields')
    ticks = [int(v) for v in fields]
    if len(ticks) < 6 or max(ticks) > 65535 or min(ticks) < 20:
        raise ValueError('invalid capture')
    if len(ticks) % 2:
        ticks.append(10000)  # marks end with an idle interval in X04G
    return encode_us(ticks,int(record['frequency']))


def profile(path, blob, stats):
    parts = PurePosixPath(path).parts
    if len(parts)<4 or parts[1] not in KINDS or not allowed(path):
        return None
    brand = limited(parts[2],100)
    model = clean(PurePosixPath(path).stem).strip('.')
    model = re.sub('^'+re.escape(brand)+r'[\s-]+','',model,flags=re.I) or model
    if not brand or not model:
        return None
    buttons = []
    seen = set()
    for r in records(blob):
        name = title(r.get('name',''))
        if not name or not allowed(r['name']):
            continue
        try:
            hz,code = convert(r)
        except (KeyError, ValueError):
            stats['ignored'] += 1
            continue
        if (hz,code) in seen:
            continue
        seen.add((hz,code))
        buttons.append(dict(name=name,hz=hz,code=code))
        stats[r.get('protocol','raw')] += 1
    if not buttons:
        return None
    buttons.sort(key=lambda b:CORE.get(b['name'],len(CORE)))
    return dict(brand=brand,model=model,category=KINDS[parts[1]],
                origin='Flipper-IRDB',ref=path,buttons=buttons)


def compile_profiles(folder,out):
    stats = Counter()
    with ZipFile(folder/'old-flipper.zip') as old, ZipFile(folder/'Lucaslhm.zip') as new:
        if old.comment != OLD or new.comment != NEW:
            raise ValueError('Unrecognized Flipper-IRDB snapshots')
        old_names, crcs, hashes = set(),set(),set()
        for i in old.infolist():
            if i.filename.lower().endswith('.ir'):
                old_names.add(filename(i.filename))
                crcs.add(i.CRC)
                hashes.add(legacy_signature(old.read(i)))
        with out.open('w',encoding='utf8',newline='\n') as dest:
            for i in sorted(new.infolist(),key=lambda f:f.filename):
                path = i.filename
                if not path.endswith('.ir') or path.split('/')[1] not in KINDS:
                    continue
                if filename(path) in old_names or i.CRC in crcs or i.file_size>2_000_000:
                    continue
                blob = new.read(i)
                signature = legacy_signature(blob)
                if signature in hashes:
                    continue
                try:
                    entry = profile(path,blob,stats)
                except UnicodeDecodeError:
                    continue
                if entry:
                    hashes.add(signature)
                    stats['profiles'] += 1
                    stats['buttons'] += len(entry['buttons'])
                    dest.write(json.dumps(entry,ensure_ascii=False,separators=(',',':'))+'\n')
    return stats


if __name__ == '__main__':
    cli = argparse.ArgumentParser()
    cli.add_argument('--inputs',type=Path,default=ROOT/'catalog-size')
    cli.add_argument('--output',type=Path,default=ROOT/'flipper.ndjson')
    args = cli.parse_args()
    print(compile_profiles(args.inputs,args.output))
