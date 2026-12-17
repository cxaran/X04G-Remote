"""Run: python -m unittest discover -s tools -p test_build_ir.py -v"""
import base64
from collections import Counter
import json
from pathlib import Path
import struct
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

from build_ir import (
    broadlink, encode_us, excluded, infer_category, metadata, profile, profiles,
    pronto, smart_title, translate,
)


def unpack(data):
    hz, code = data
    octets = base64.b64decode(code, validate=True)
    return hz, list(struct.unpack(f'<{len(octets) // 2}H', octets))


def packet(data, repeat=0, marker=0x26, tail=b''):
    full = struct.pack('<BBH', marker, repeat, len(data)) + data + tail
    return base64.b64encode(full).decode('ascii')


HEX = '0000 006D 0003 0000 0156 00AB 0015 0015 0015 003F'
BL = bytes.fromhex('00 01 12 89 11 11 11 00 0d 05')


class EncodingTests(unittest.TestCase):
    def test_learned_hex_frequency_and_pulses(self):
        self.assertEqual(unpack(pronto(HEX)), (38029, [8993, 4497, 552, 552, 552, 1657]))
        self.assertEqual(pronto(HEX), pronto(HEX.replace('0003 0000', '0000 0003')))
        self.assertEqual(pronto(HEX), pronto(HEX.replace('0003 0000', '0003 0001') + ' 0001 0002'))
        self.assertEqual(pronto(HEX.replace('006D', '0073'))[0], 36045)

    def test_invalid_learned_data(self):
        for value in (HEX.replace('006D', '0000'), HEX.replace('0000', '0100', 1),
                      HEX + ' 000A', HEX[:-1], HEX.replace('006D', '0001'),
                      HEX.replace('0015', 'FFFF'), HEX.replace('0015', '0000')):
            with self.subTest(value=value), self.assertRaises(ValueError):
                pronto(value)

    def test_broadlink_endianness_and_terminal_space(self):
        self.assertEqual(unpack(broadlink(packet(BL))),
                         (38000, [8998, 4499, 558, 558, 558, 65535]))
        self.assertEqual(broadlink(packet(BL)), broadlink(packet(BL, tail=b'\x00' * 4)))
        self.assertEqual(broadlink(packet(BL)), broadlink(packet(BL[:-2], tail=b'\r\x05')))
        self.assertEqual(broadlink(packet(BL), 42000)[0], 42000)

    def test_repetitions_do_not_clip_internal_spaces(self):
        timings = bytes([3, 7, 3, 5, 3, 6])
        self.assertEqual(unpack(broadlink(packet(timings, repeat=1)))[1],
                         [99, 230, 99, 164, 99, 197] * 2)
        with self.assertRaises(ValueError):
            broadlink(packet(BL, repeat=1))

    def test_unsupported_packets_rejected(self):
        for value in (packet(BL, marker=0xb2), packet(BL, marker=0xb1),
                      packet(BL, marker=0xd7), packet(BL, marker=0xb4),
                      packet(BL, tail=b'\x01'), packet(BL[:-1]), '!!', '', None):
            with self.subTest(value=value), self.assertRaises(ValueError):
                broadlink(value)

    def test_model_and_hardware_bounds(self):
        for timings, hz in (([20] * 5, 38000), ([19] * 6, 38000), ([20] * 4098, 38000),
                            ([20] * 6, 19000), ([50] * 6, 61000), ([50000] * 40, 38000)):
            with self.assertRaises(ValueError):
                encode_us(timings, hz)
        self.assertEqual(encode_us([20] * 4096, 20000)[0], 20000)


class ProfileTests(unittest.TestCase):
    def test_names_and_frequencies(self):
        for key, expected in [('volumeUp', 'Volumen +'), ('CH_DN', 'Canal −'),
                              ('OK', 'OK'), ('cursor_left', 'Izquierda'),
                              ('on/off', 'Encendido'), ('Power Off', 'Apagar'),
                              ('Input', 'Entrada'), ('CHANNELUP', 'Canal +')]:
            self.assertEqual(translate(key), expected)
        self.assertEqual(smart_title('climate', ('cool', 'auto', 'swing', '24')),
                         'Frío · 24° · vent. auto · oscilar')
        self.assertEqual(smart_title('climate', ('heat', 'low', '75')),
                         'Calor · 75° · vent. baja')
        self.assertEqual(smart_title('fan', ('default', 'high')), 'Velocidad alta')

    def test_no_access_or_service_actions(self):
        for name in ('Factory_Reset', 'service menu', 'IN-STOP', 'garáge door',
                     'gate', 'unlock', 'Wipe data', 'Delete', 'TEST', 'reboot'):
            self.assertTrue(excluded(name))
        self.assertFalse(excluded('Fosgate'))
        self.assertFalse(excluded('Shift clock'))

    def test_categories(self):
        self.assertEqual(infer_category('Audio', 'Integra', 'NEC-D2-AC'), 'Audio')
        self.assertEqual(infer_category('Reproductor', 'VCR', 'VCR TV'), 'Reproductor')
        self.assertEqual(infer_category('Otros', 'Hampton', 'Window AC'), 'Aire acondicionado')
        self.assertEqual(infer_category('Climatización', 'Woozoo', 'Globe fan'), 'Ventilador')
        self.assertIsNone(metadata({}, ['TV', 'Weird', 'garage_door.json'], 'OpenInfrared'))

    def test_dedup_priority_and_filtering(self):
        raw = {'Source': HEX, 'power': HEX, 'factory': HEX, 'odd': 'f',
               'mute': HEX.replace('006D', '0073')}
        stats = Counter()
        p = profile(raw, ['TV', 'DemoCo', 'DemoCo_Sala.json'],
                    'OpenInfrared', 'file.json', stats)
        self.assertEqual(p['model'], 'Sala')
        self.assertEqual([item['name'] for item in p['buttons']], ['Encendido', 'Silencio'])
        self.assertEqual(stats['same_button'], 1)

    def test_archive_is_read_only_and_ref_is_reproducible(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / 'fixtures.zip'
            ref = 'data/codes/climate/1000.json'
            doc = dict(manufacturer='Ejemplo', supportedModels=['Interior'],
                       commandsEncoding='Base64', supportedController='Broadlink',
                       commands={'off': packet(BL, marker=0xb2),
                                 'cool': {'auto': {'24': packet(BL)}}})
            with ZipFile(path, 'w') as z:
                z.writestr(ref, json.dumps(doc))
                z.writestr('data/../bad.json', 'no')
                z.writestr('data/codes/climate/bad.json', '{}{}')
            stats = Counter()
            records = list(profiles(path, 'SmartIR', stats))
            self.assertEqual(len(records), 1)
            self.assertEqual(records[0]['ref'], ref)
            self.assertEqual(len(records[0]['buttons']), 1)
            self.assertEqual(stats['not_broadlink_ir'], 1)
            self.assertEqual(stats['malformed_profile'], 1)
            self.assertEqual(list(Path(tmp).iterdir()), [path])


if __name__ == '__main__':
    unittest.main()

