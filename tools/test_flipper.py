"""Offline synthetic tests for the Flipper-IRDB converter."""
import base64
import struct
import unittest
from collections import Counter

if __package__:
    from . import flipper as ir
else:
    import flipper as ir

EXAMPLE = b"""Filetype: IR signals file
Version: 1
#
name: Vol_up
type: parsed
protocol: NEC
address: 01 00 00 00
command: 02 00 00 00
#
name: Menu
type: raw
frequency: 40000
duty_cycle: 0.33
data: 250 750 500 500 250 750 500
"""


def pulses(b64):
    blob = base64.b64decode(b64,validate=True)
    return struct.unpack(f'<{len(blob)//2}H',blob)


class TestFlipper(unittest.TestCase):
    def test_nec_samsung_bytes_and_order(self):
        for proto, addr, cmd, transmitted in [
                ('NEC',0x81,2,b'\x81\x7e\x02\xfd'),
                ('Samsung32',0x81,2,b'\x81\x81\x02\xfd'),
                ('NECext',0x1281,0x7f80,b'\x81\x12\x80\x7f')]:
            hz, data = ir.parsed(proto,addr,cmd)
            self.assertEqual(hz,38000)
            p = pulses(data)
            self.assertEqual(len(p),68)
            mark, long_space = (550,1650) if proto=='Samsung32' else (560,1690)
            self.assertEqual(p[:2],(4500 if proto=='Samsung32' else 9000,4500))
            self.assertEqual(p[2::2],(mark,)*33)
            self.assertEqual(p[3:-1:2],tuple(
                long_space if byte & (1<<n) else mark
                for byte in transmitted for n in range(8)))
            if proto=='Samsung32':
                self.assertEqual(p[-1],46000)
            else:
                self.assertEqual(sum(p),110000)
        self.assertEqual(ir.u32('34 12 00 00'),0x1234)

    def test_raw_interval_validation(self):
        sample = list(ir.records(EXAMPLE))[1]
        hz, data = ir.convert(sample)
        self.assertEqual(hz,40000)
        self.assertEqual(pulses(data),(250,750,500,500,250,750,500,10000))
        for change in [
                {'data':'20 20 20 20 20'}, {'data':'20 20 20 20 20 65536'},
                {'data':'20 19 20 20 20 20'}, {'data':'2500 '*1024},
                {'frequency':'0'}, {'duty_cycle':'NaN'}, {'type':'unknown'}]:
            with self.assertRaises(ValueError):
                ir.convert({**sample,**change})

    def test_bad_protocol_or_value(self):
        for args in [('NEC',256,0), ('NECext',0,0x10000),
                     ('Samsung32',0,256),('RC5',1,1)]:
            with self.assertRaises(ValueError):
                ir.parsed(*args)
        for bad in ['0 0 0 0','x0 aa aa aa','00 00']:
            with self.assertRaises(ValueError):
                ir.u32(bad)

    def test_legacy_signature(self):
        renamed = EXAMPLE.replace(b'Vol_up', b'Louder').replace(b'#', b'# Other')
        self.assertEqual(ir.legacy_signature(EXAMPLE),ir.legacy_signature(renamed))
        self.assertEqual(ir.filename('A/Foo_Bar.ir'),ir.filename('B/FOO-bar.IR'))

    def test_rejected_service_and_unknown_category(self):
        stats = Counter()
        self.assertIsNone(ir.profile('T/_Converted_/B/test.ir',EXAMPLE,stats))
        self.assertIsNone(ir.profile('T/TVs/B/Service.ir',EXAMPLE,stats))
        profile = ir.profile('T/TVs/B/B_10.ir',EXAMPLE,stats)
        self.assertEqual(profile['model'],'10')
        self.assertEqual({b['name'] for b in profile['buttons']},{'Volumen +','Menú'})
        altered = EXAMPLE.replace(b'name: Menu',b'name: Factory_Reset')
        self.assertEqual(len(ir.profile('T/TVs/B/B_10.ir',altered,stats)['buttons']),1)


if __name__ == '__main__':
    unittest.main()
