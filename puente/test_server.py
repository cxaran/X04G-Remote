"""Offline only. Run python3 -B -m unittest -v test_server in this directory."""
import base64
import io
import json
import os
import sqlite3
import struct
import time
import unittest
import zlib
from types import SimpleNamespace
from unittest.mock import patch

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

import server


IP = "192.168.0.77"
MAC = "02:00:00:00:00:23"
LEGACY = b"fixed-08.example"
ALIAS = b"mobile-09.test"
CONFIG = {"ip": IP, "mac": MAC, "request": "12" * 32, "response": "34" * 32,
          "legacy_host": LEGACY.decode("ascii"), "request2": "56" * 32, "response2": "78" * 32}
REQUEST = AESGCM(bytes.fromhex(CONFIG["request"]))
RESPONSE = AESGCM(bytes.fromhex(CONFIG["response"]))
REQUEST2 = AESGCM(bytes.fromhex(CONFIG["request2"]))
RESPONSE2 = AESGCM(bytes.fromhex(CONFIG["response2"]))


def envelope(seq, cmd, content):
    data = struct.pack(">IIII", 0x55AA, seq, cmd, len(content) + 8) + content
    return data + struct.pack(">II", zlib.crc32(data), 0xAA55)


def pseudo(seq=1, cmd=10):
    # Deliberately synthetic bytes. No key, Tuya payload, radio or IR data.
    return envelope(seq, cmd, (b"3.3" + bytes(12) if cmd == 7 else b"") + bytes(32))


def reply(seq=1, cmd=10, error=0):
    return envelope(seq, cmd, struct.pack(">I", error) + bytes(32))


def seal(data=None, when=None, *, v2=None, nonce=None):
    stamp = int(time.time()) if when is None else when
    frame = base64.b64encode(pseudo() if data is None else data).decode("ascii")
    text = json.dumps({"frame": frame, "time": stamp}).encode("utf-8")
    nonce = os.urandom(12) if nonce is None else nonce
    if v2 is not None:
        return b"X4G2" + nonce + REQUEST2.encrypt(nonce, text, b"X04G-REQ-2|" + v2)
    return nonce + REQUEST.encrypt(nonce, text, b"X04G-REQ-1")


def decode(data, sent, *, v2=None):
    if v2 is not None:
        aad = b"X04G-RES-2|" + v2 + b"|" + sent[4:16]
        return json.loads(RESPONSE2.decrypt(data[:12], data[12:], aad))
    return json.loads(RESPONSE.decrypt(data[:12], data[12:], b"X04G-RES-1" + sent[:12]))


def post(body, host=LEGACY, fields=b""):
    return (b"POST /v1/l20 HTTP/1.1\r\nHost: " + host
            + b"\r\nContent-Type: Application/Octet-Stream\r\n"
            + b"X-Forwarded-For: 198.51.100.42\r\n" + fields
            + b"Content-Length: " + str(len(body)).encode("ascii") + b"\r\n\r\n" + body)


class Fake:
    def __init__(self, data, limit=4096):
        self.stream = io.BytesIO(data)
        self.limit = limit
        self.sent = []
        self.target = None
        self.refused = False
        self.fault = False
        self.closed = False

    def settimeout(self, timeout):
        assert 0 < timeout <= 5

    def connect(self, target):
        self.target = target
        if self.refused:
            raise ConnectionRefusedError()

    def sendall(self, data):
        self.sent.append(data)
        if self.fault:
            raise TimeoutError()

    def recv(self, count):
        return self.stream.read(min(count, self.limit))

    def __enter__(self):
        return self

    def __exit__(self, *args):
        self.closed = True


class TestRelay(unittest.TestCase):
    def setUp(self):
        # Multiple independent connections to the same in-memory store model
        # restarts without writing any key or fixture to the filesystem.
        connect = sqlite3.connect
        self.path = "file:relay?mode=memory&cache=shared"
        keeper = connect(self.path, uri=True)
        self.addCleanup(keeper.close)
        self.enterContext(patch.object(server.sqlite3, "connect",
                                       side_effect=lambda *a, **kw: connect(*a, uri=True, **kw)))
        self.tcp = self.enterContext(patch.object(server.socket, "socket"))
        self.arp = self.enterContext(patch.object(server, "arp_table", return_value={IP: MAC}))
        self.device = Fake(reply(), 3)
        self.tcp.return_value = self.device
        self.relay = server.Relay(CONFIG, self.path)

    def ask(self, message=None, *, v2=None, host=None):
        message = message if message is not None else seal()
        if host is None:
            host = LEGACY if v2 is None else v2
        return decode(self.relay.respond(message, host), message, v2=v2)

    def http(self, message, host, fields=b"", *, ok=True):
        channel = Fake(post(message, host, fields), 3)
        server.Handler(channel, ("127.0.0.1", 50000), SimpleNamespace(relay=self.relay))
        heads, wire = channel.sent[0].split(b"\r\n\r\n", 1)
        self.assertTrue(heads.startswith(b"HTTP/1.1 200 OK" if ok else b"HTTP/1.1 404"))
        self.assertIn(b"Cache-Control: no-store", heads)
        self.assertIn(b"Content-Length: %d" % len(wire), heads)
        if not ok:
            self.assertEqual(wire, b"")
        return wire

    def test_private_network_is_instance_specific(self):
        for cidr, address in (("10.1.4.0/24", "10.1.4.10"),
                              ("172.31.255.0/24", "172.31.255.254"),
                              ("192.168.4.0/30", "192.168.4.1")):
            relay = server.Relay(dict(CONFIG, ip=address, network=cidr), self.path)
            self.assertTrue(server.allowed(address, relay.network))
            self.assertFalse(server.allowed(IP, relay.network))
            self.assertTrue(server.allowed(IP, self.relay.network))

    def test_reject_non_private_or_mismatched_networks(self):
        for cidr in ("0.0.0.0/0", "100.64.0.0/10", "10.0.0.0/7", "10.0.0.0/8",
                     "192.168.0.1/24", "192.168.0.0/31", "192.168.0.0/32", None):
            with self.assertRaises(ValueError):
                server.Relay(dict(CONFIG, network=cidr), self.path)

    def test_http_round_trip_and_reply_binding(self):
        body = seal()
        channel = Fake(post(body), 3)
        server.Handler(channel, ("127.0.0.1", 50000), SimpleNamespace(relay=self.relay))
        headers, wire = channel.sent[0].split(b"\r\n\r\n", 1)
        self.assertTrue(headers.startswith(b"HTTP/1.1 200 OK"))
        self.assertIn(b"Cache-Control: no-store", headers)
        self.assertIn(b"Content-Length: %d" % len(wire), headers)
        self.assertEqual(decode(wire, body), {"ip": IP, "frame": base64.b64encode(reply()).decode()})
        with self.assertRaises(InvalidTag):
            decode(wire, seal())
        self.assertEqual(self.device.target, (IP, 6668))
        self.assertEqual(self.device.sent, [pseudo()])
        self.assertTrue(self.device.closed)

    def test_untrusted_http(self):
        body = seal()
        valid = post(body)
        for host in (b"localhost:18724", b"127.0.0.1:18724", LEGACY.upper()):
            self.assertEqual(server.http_body(Fake(post(body, host))), (body, host.lower()))
        for invalid in (
                valid.replace(b"POST", b"GET"), valid.replace(b"/v1/l20", b"/v1/l20?x"),
                post(body, b"other.test"), post(body, fields=b"Transfer-Encoding: chunked\r\n"),
                post(body, fields=b"host: fixed-08.example\r\n"),
                post(body, fields=b"Content-Length: 30000\r\n"),
                post(body, fields=b"x: " + b"0" * 17000 + b"\r\n"),
                valid.replace(b"Content-Length", b"Content-Length "),
                valid.replace(b"Content-Length: ", b"Content-Length: 999999"),
                valid.replace(b"Octet-Stream", b"json"), valid[:-1], valid + valid,
                post(body[:-1] + bytes([body[-1] ^ 1]))):
            channel = Fake(invalid)
            server.Handler(channel, ("127.0.0.1", 1), SimpleNamespace(relay=self.relay))
            self.assertTrue(channel.sent[0].startswith(b"HTTP/1.1 404"))
            self.assertEqual(channel.sent[0].split(b"\r\n\r\n")[1], b"")
        self.tcp.assert_not_called()

    def test_configuration_fails_closed(self):
        invalid = [
            {"ip": "192.168.1.23"}, {"ip": "192.168.0.255"}, {"ip": "127.0.0.1"},
            {"ip": "192.168.0.0"}, {"ip": "bad.test"}, {"mac": "ff:ff:ff:ff:ff:ff"},
            {"mac": "00:00:00:00:00:00"}, {"request": "a" * 63},
            {"response": CONFIG["request"]}, {"url": "invalid"},
            {"legacy_host": "fixed.test:443"}, {"legacy_host": "127.0.0.1"},
            {"legacy_host": "10.0.1.1:1"}, {"legacy_host": "localhost:18724"},
            {"request2": "abc"}, {"request2": CONFIG["request"]},
            {"response2": CONFIG["request2"]}, {"response2": CONFIG["response"]},
            {"request": "ab" * 32, "response2": "AB" * 32},
        ]
        for overrides in invalid:
            with self.assertRaises(ValueError):
                server.Relay({**CONFIG, **overrides}, self.path)
        for missing in CONFIG:
            with self.assertRaises(ValueError):
                server.Relay({k: v for k, v in CONFIG.items() if k != missing}, self.path)
        self.tcp.assert_not_called()

    def test_08_legacy_strict_host_and_loopback(self):
        forwarded = b"Forwarded: host=fixed-08.example\r\nX-Forwarded-Host: fixed-08.example\r\n"
        for host in (ALIAS, LEGACY + b":443", b"localhost", b"127.0.0.1:80",
                     b"localhost:18724.example", b"user@fixed-08.example"):
            self.http(seal(), host, forwarded, ok=False)
        self.tcp.assert_not_called()
        for host in (LEGACY.upper(), b"LOCALHOST:18724", b"127.0.0.1:18724"):
            self.device.stream = io.BytesIO(reply())
            msg = seal()
            self.assertEqual(decode(self.http(msg, host), msg)["ip"], IP)

    def test_09_new_aliases_without_restarting(self):
        forwarded = b"X-Forwarded-Host: proxy.example\r\nForwarded: host=another.test\r\n"
        for host, actual in ((ALIAS, ALIAS.upper() + b":8443"), (LEGACY, LEGACY),
                             (b"some-2.host.test", b"Some-2.HOST.Test"),
                             (b"a.example", b"a.example:1"), (b"b.example", b"b.example:65535")):
            self.device.stream = io.BytesIO(reply())
            msg = seal(v2=host)
            wire = self.http(msg, actual, forwarded)
            self.assertEqual(decode(wire, msg, v2=host),
                             {"ip": IP, "frame": base64.b64encode(reply()).decode()})
            with self.assertRaises(InvalidTag):
                decode(wire, msg, v2=b"proxy.example")
            with self.assertRaises(InvalidTag):
                decode(wire, seal(v2=host), v2=host)
            with self.assertRaises(InvalidTag):
                decode(wire, msg)
        self.assertEqual(self.device.sent, [pseudo()] * 5)

    def test_09_reject_local_ip_malformed_hosts_and_ports(self):
        bad = (b"", b".", b"hostname", b"localhost", b"localhost:18724",
               b"127.0.0.1:18724", b"192.168.0.77", b"10.0.0.1", b"127.1", b"0x7f.0.0.1",
               b"[::1]:443", b"::1", b"::ffff:127.0.0.1", b"host.localhost", b"host.local",
               b"host.lan", b"host.localdomain", b"host.internal", b"host.home",
               b"home.arpa", b"host.home.arpa", b"host.onion",
               b"a b.test", b"a\tb.test", b"first.test other.test", b"a.test: 443",
               b"a@b.test", b"abc.test@a.test", b"*.test", b"_srv.test", b"host.test.",
               b"host..test", b".host.test", b"host-.test", b"-host.test", b"host.1a",
               b"host.t", b"host.test/x", b"host.test?x", b"host.test#x", b"host.test,other.test",
               b"https://host.test", b"host.test:", b"host.test:0", b"host.test:65536",
               b"host.test:+443", b"host.test:-1", b"host.test:443:443", b"host.test:foo",
               b"host.test:123456", b"\xc3\xa9.test", b"a" * 64 + b".test", b"x." * 125 + b"test")
        for name in bad:
            with self.subTest(name=name):
                with self.assertRaises(ValueError):
                    server.domain(name)
                self.http(seal(v2=name), name, ok=False)
        self.assertEqual(server.domain(b"x" * 63 + b".test"), b"x" * 63 + b".test")
        self.tcp.assert_not_called()

    def test_09_downgrade_marker_and_forwarded_host_rejected(self):
        msg = seal(v2=ALIAS)
        self.http(msg, LEGACY, b"Forwarded: host=mobile-09.test\r\n"
                              b"X-Forwarded-Host: mobile-09.test\r\n", ok=False)
        self.http(msg, ALIAS, b"HoSt: mobile-09.test\r\n", ok=False)
        self.http(msg, b" " + ALIAS, ok=False)
        self.http(msg, ALIAS + b" ", ok=False)
        self.http(msg, ALIAS + b"\t", ok=False)
        self.http(seal(nonce=b"X4G2" + bytes(8)), LEGACY, ok=False)
        self.http(b"X4G2" + seal(), LEGACY, ok=False)
        self.http(seal(v2=LEGACY)[4:], LEGACY, ok=False)
        self.http(seal(v2=ALIAS.upper()), ALIAS, ok=False)
        self.http(msg[:-1] + bytes([msg[-1] ^ 1]), ALIAS, ok=False)
        self.tcp.assert_not_called()

    def test_09_ticket_binds_host_and_protocol(self):
        for source, target in ((None, LEGACY), (LEGACY, None), (ALIAS, LEGACY),
                               (ALIAS, b"other.test")):
            self.device.stream = io.BytesIO(reply())
            self.ask(seal(v2=source), v2=source)
            self.assertEqual(self.ask(seal(pseudo(2, 7), v2=target), v2=target), {"error": "offline"})
        self.device.stream = io.BytesIO(reply())
        self.ask(host=b"127.0.0.1:18724")
        self.assertEqual(self.ask(seal(pseudo(2, 7))), {"error": "offline"})
        self.assertEqual(self.device.sent, [pseudo()] * 5)

    def test_09_control_and_durable_replay_protection(self):
        msg = seal(v2=ALIAS)
        self.assertEqual(self.ask(msg, host=ALIAS.upper() + b":443", v2=ALIAS)["ip"], IP)
        self.device.stream = io.BytesIO(reply(2, 7))
        command = seal(pseudo(2, 7), v2=ALIAS)
        self.assertEqual(self.ask(command, v2=ALIAS)["ip"], IP)
        self.relay = server.Relay(CONFIG, self.path)
        for replay in (msg, command):
            self.assertEqual(self.ask(replay, v2=ALIAS), {"error": "duplicate"})
        self.assertEqual(self.device.sent, [pseudo(), pseudo(2, 7)])

    def test_replay_survives_restart(self):
        msg = seal()
        self.assertIn("frame", self.ask(msg))
        self.relay = server.Relay(CONFIG, self.path)
        self.assertEqual(self.ask(msg), {"error": "duplicate"})
        self.assertEqual(self.ask(seal(pseudo(2, 7))), {"error": "offline"})
        self.assertEqual(self.device.sent, [pseudo()])

    def test_clock_skew_busy_rate_and_offline(self):
        for delta in (100, -100):
            self.assertEqual(self.ask(seal(when=int(time.time()) + delta)), {"error": "clock"})
        with self.relay.gate:
            self.assertEqual(self.ask(), {"error": "busy"})
        self.tcp.assert_not_called()
        self.device.refused = True
        self.relay.rate = server.Window(1, 10)
        self.assertEqual(self.ask(), {"error": "offline"})
        self.assertEqual(self.ask(), {"error": "busy"})
        self.assertFalse(self.device.sent)

    def test_invalid_payloads(self):
        data = pseudo()
        for bad in (data[:-1], data + b"x", pseudo(1, 8), data[:20] + b"x" + data[21:],
                    envelope(1, 10, bytes(1040)), envelope(1, 7, bytes(16)),
                    envelope(1, 10, bytes(31)), envelope(1, 7, b"3.4" + bytes(28))):
            with self.assertRaises(ValueError):
                self.ask(seal(bad))
        self.tcp.assert_not_called()

    def test_mismatch_after_connection(self):
        self.arp.side_effect = [{IP: MAC}, {IP: "02:00:00:00:00:24"}]
        self.assertEqual(self.ask(), {"error": "offline"})
        self.assertTrue(self.device.closed)
        self.assertFalse(self.device.sent)
        self.assertIsNone(self.relay.ticket)

    def test_query_then_single_correlated_control_after_dhcp(self):
        ip = "192.168.0.115"
        self.arp.return_value = {ip: MAC}
        # A status and an unrelated sequence must both be ignored.
        self.device.stream = io.BytesIO(reply(1, 8) + reply(2, 10) + reply(1, 10, 1))
        self.assertEqual(self.ask()["ip"], ip)
        control = Fake(reply(2, 7), 1)
        self.tcp.return_value = control
        msg = seal(pseudo(2, 7))
        self.assertEqual(self.ask(msg)["ip"], ip)
        self.assertEqual(control.target, (ip, 6668))
        self.assertEqual(self.ask(msg), {"error": "duplicate"})
        self.assertEqual(self.ask(seal(pseudo(2, 7))), {"error": "offline"})
        self.assertEqual(control.sent, [pseudo(2, 7)])

    def test_no_control_without_fresh_query(self):
        self.assertEqual(self.ask(seal(pseudo(2, 7))), {"error": "offline"})
        self.tcp.assert_not_called()
        self.ask()
        self.assertEqual(self.ask(seal(pseudo(3, 7))), {"error": "offline"})
        self.device.stream = io.BytesIO(reply())
        self.ask()
        with patch.object(server.time, "monotonic", return_value=time.monotonic() + 16):
            self.assertEqual(self.ask(seal(pseudo(2, 7))), {"error": "offline"})
        self.assertEqual(self.device.sent, [pseudo(), pseudo()])

    def test_uncertain_write_never_retried(self):
        self.ask()
        control = Fake(b"")
        control.fault = True
        self.tcp.return_value = control
        msg = seal(pseudo(2, 7))
        self.assertEqual(self.ask(msg), {"error": "uncertain"})
        self.assertEqual(self.ask(msg), {"error": "duplicate"})
        self.assertEqual(self.ask(seal(pseudo(2, 7))), {"error": "offline"})
        self.assertEqual(control.sent, [pseudo(2, 7)])

    def test_corrupt_empty_or_wrong_reply_never_grants_control(self):
        for bad in (b"", reply()[:-1], reply(2), reply(1, 7), reply(error=2),
                    envelope(1, 10, bytes(4)), reply()[:22] + b"x" + reply()[23:]):
            sock = Fake(bad)
            self.tcp.return_value = sock
            self.assertEqual(self.ask(), {"error": "uncertain"})
            self.assertIsNone(self.relay.ticket)
            self.assertEqual(sock.sent, [pseudo()])


if __name__ == "__main__":
    unittest.main()
