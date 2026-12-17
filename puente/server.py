"""Authenticated X04G relay. No Tuya key, control codes or user-selected destinations."""
import base64
import contextlib
import ipaddress
import json
import os
from pathlib import Path
import re
import socket
import socketserver
import sqlite3
import stat
import struct
import threading
import time
import zlib
from collections import deque, namedtuple

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM


LISTEN = ("127.0.0.1", 18724)
LOCAL_V1 = {b"127.0.0.1:18724", b"localhost:18724"}
V2 = b"X4G2"
KEYS = ("request", "response", "request2", "response2")
LABEL = re.compile(rb"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?")
LOCAL_TLDS = {b"local", b"localhost", b"lan", b"localdomain", b"internal", b"home", b"onion"}
Ticket = namedtuple("Ticket", "seq ip expires origin")
HOME = ipaddress.IPv4Network("192.168.0.0/24")
DATA = Path.home() / ".local/share/x04g-l20"
QUERY, CONTROL = 10, 7
MAX_WIRE, MAX_HTTP = 65536, 90000
HEADER = struct.Struct(">IIII")
TRAILER = struct.Struct(">II")
SKEW = 90


def domain(authority, *, allow_port=True):
    """The HTTP Host is an authentication context only. Never resolve it."""
    name, sep, port = authority.lower().partition(b":")
    if sep and (not allow_port or not re.fullmatch(rb"[0-9]{1,5}", port)
                or not 1 <= int(port) <= 65535):
        raise ValueError("Port")
    parts = name.split(b".")
    if (len(name) > 253 or len(parts) < 2
            or not all(LABEL.fullmatch(part) for part in parts)
            or not re.fullmatch(rb"[a-z]{2,63}", parts[-1])
            or parts[-1] in LOCAL_TLDS or parts[-2:] == [b"home", b"arpa"]):
        raise ValueError("Host")
    return name


PRIVATE_RANGES = tuple(ipaddress.IPv4Network(cidr) for cidr in
                       ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"))


def private_network(value):
    if not isinstance(value, str):
        raise ValueError("Expected a private IPv4 network")
    network = ipaddress.IPv4Network(value, strict=True)
    if (str(network) != value or network.prefixlen > 30
            or not any(network.subnet_of(block) for block in PRIVATE_RANGES)):
        raise ValueError("Expected a private IPv4 network in CIDR notation")
    return network


def allowed(ip, network=HOME):
    addr = ipaddress.IPv4Address(ip)
    return (str(addr) == ip and addr in network and
            addr not in (network.network_address, network.broadcast_address))


def load_config(path):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, "rb") as handle:
        st = os.fstat(fd)
        if (st.st_uid != os.getuid() or not stat.S_ISREG(st.st_mode)
                or stat.S_IMODE(st.st_mode) != 0o600 or st.st_size > 1024):
            raise ValueError("Invalid config permissions")
        return json.load(handle)


def arp_table(network=HOME):
    """Resolved Ethernet entries only. No DNS, discovery packets or network scans."""
    table = {}
    with open("/proc/net/arp", "rt", encoding="ascii") as arp:
        next(arp, None)
        for line in arp:
            fields = line.split()
            if len(fields) < 6:
                continue
            ip, medium, flags, mac = fields[:4]
            if int(medium, 16) == 1 and int(flags, 16) & 2 and allowed(ip, network):
                mac = mac.lower()
                # Ambiguous interfaces for the same address fail closed.
                table[ip] = mac if table.get(ip, mac) == mac else ""
    return table


def packet(data, *, incoming=False):
    if not 28 <= len(data) <= MAX_WIRE:
        raise ValueError("Length")
    magic, seq, cmd, size = HEADER.unpack_from(data)
    crc, end = TRAILER.unpack_from(data, len(data) - 8)
    if (magic != 0x55AA or size != len(data) - 16 or end != 0xAA55
            or zlib.crc32(data[:-8]) != crc):
        raise ValueError("Invalid envelope")
    if not incoming:
        if cmd not in (QUERY, CONTROL):
            raise ValueError("Command")
        prefix = b"3.3" + bytes(12) if cmd == CONTROL else b""
        count = size - 8 - len(prefix)
        if (not data.startswith(prefix, 16) or count < 16 or count % 16
                or (cmd == QUERY and count > 1024)):
            raise ValueError("Payload")
    return seq, cmd


def recv(sock, count, end):
    remaining = end - time.monotonic()
    if remaining <= 0:
        raise TimeoutError()
    sock.settimeout(remaining)
    part = sock.recv(count)
    if not part:
        raise EOFError()
    return part


def read_exact(sock, count, end):
    data = bytearray()
    while len(data) < count:
        data.extend(recv(sock, count - len(data), end))
    return bytes(data)


def matching_reply(sock, seq, cmd):
    end = time.monotonic() + 3
    for _ in range(8):
        head = read_exact(sock, 16, end)
        magic, _, _, size = HEADER.unpack(head)
        if magic != 0x55AA or not 12 <= size <= MAX_WIRE - 16:
            raise ValueError("Invalid reply")
        data = head + read_exact(sock, size, end)
        if packet(data, incoming=True) != (seq, cmd):
            continue
        if cmd == QUERY:
            # The app alone can decrypt and verify a status response, including
            # firmware that returns an encrypted DP_QUERY error with code 1.
            content = data[20:-8]
            if len(content) % 16 == 15 and content.startswith(b"3.3"):
                content = content[15:]
            if not content or len(content) % 16 or int.from_bytes(data[16:20], "big") not in (0, 1):
                raise ValueError("Invalid query response")
        return data
    raise ValueError("No matching reply")


class Window:
    def __init__(self, limit, seconds):
        self.limit, self.seconds = limit, seconds
        self.entries = deque()
        self.lock = threading.Lock()

    def admit(self):
        with self.lock:
            now = time.monotonic()
            while self.entries and self.entries[0] <= now - self.seconds:
                self.entries.popleft()
            if len(self.entries) >= self.limit:
                return False
            self.entries.append(now)
            return True


class Replay:
    """Durably reserve a nonce before any attempt to send, including after restart."""
    def __init__(self, path):
        self.path = path
        self.lock = threading.Lock()
        with contextlib.closing(sqlite3.connect(path)) as db:
            db.execute("CREATE TABLE IF NOT EXISTS seen(nonce BLOB PRIMARY KEY, at INTEGER NOT NULL)")

    def reserve(self, nonce, now):
        with self.lock, contextlib.closing(sqlite3.connect(self.path, timeout=1)) as db:
            db.execute("PRAGMA synchronous=FULL")
            with db:
                # Retain well past the entire ±90-second acceptance interval.
                db.execute("DELETE FROM seen WHERE at < ?", (now - 600,))
                changed = db.execute("INSERT OR IGNORE INTO seen VALUES(?,?)", (nonce, now)).rowcount
            return changed == 1


class Relay:
    def __init__(self, config, db):
        if not isinstance(config, dict):
            raise ValueError("Invalid config")
        self.network = private_network(config.get("network", str(HOME)))
        if (set(config) - {"network"} != {*KEYS, "ip", "mac", "legacy_host"}
                or not all(isinstance(v, str) for v in config.values())
                or not allowed(config["ip"], self.network)
                or not re.fullmatch(r"(?:[a-f0-9]{2}:){5}[a-f0-9]{2}", config["mac"], re.I)
                or config["mac"] == "00:00:00:00:00:00" or int(config["mac"][:2], 16) & 1
                or not all(re.fullmatch("[a-fA-F0-9]{64}", config[k]) for k in KEYS)
                or len({config[k].lower() for k in KEYS}) != len(KEYS)):
            raise ValueError("Invalid config")
        self.legacy_host = domain(config["legacy_host"].encode("ascii"), allow_port=False)
        self.request = AESGCM(bytes.fromhex(config["request"]))
        self.response = AESGCM(bytes.fromhex(config["response"]))
        self.request2 = AESGCM(bytes.fromhex(config["request2"]))
        self.response2 = AESGCM(bytes.fromhex(config["response2"]))
        self.ip = config["ip"]
        self.mac = config["mac"].lower()
        self.replay = Replay(db)
        self.gate = threading.Lock()
        self.rate = Window(20, 5)
        self.ticket = None

    def exchange(self, data, seq, cmd, origin):
        if not self.gate.acquire(blocking=False):
            return {"error": "busy"}
        wrote = False
        try:
            # One query grants at most one control with the immediately
            # following sequence, destination, protocol version and host.
            ticket, self.ticket = self.ticket, None
            if cmd == CONTROL:
                if (not ticket or ticket.origin != origin or seq != ticket.seq
                        or time.monotonic() >= ticket.expires):
                    return {"error": "offline"}
                ip = ticket.ip
            else:
                known = [addr for addr, mac in arp_table(self.network).items() if mac == self.mac]
                ip = known[0] if len(known) == 1 else self.ip
            if not allowed(ip, self.network):
                return {"error": "offline"}
            with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as client:
                client.settimeout(1.5)
                client.connect((ip, 6668))
                if arp_table(self.network).get(ip) != self.mac:
                    return {"error": "offline"}
                if cmd == CONTROL and time.monotonic() >= ticket.expires:
                    return {"error": "offline"}
                wrote = True
                client.sendall(data)
                answer = matching_reply(client, seq, cmd)
            if cmd == QUERY:
                self.ip = ip
                self.ticket = Ticket((seq + 1) & 0xffffffff, ip, time.monotonic() + 15, origin)
            return {"frame": base64.b64encode(answer).decode("ascii"), "ip": ip}
        except (OSError, EOFError, ValueError):
            return {"error": "uncertain" if wrote else "offline"}
        finally:
            self.gate.release()

    def respond(self, body, host):
        if not 28 < len(body) <= MAX_HTTP:
            raise ValueError("Length")
        # A v2 marker is final, even if a v1 random nonce starts with it.
        # Never fall back to weaker host validation on decryption failure.
        if body.startswith(V2):
            if len(body) <= 32:
                raise ValueError("Length")
            name = domain(host)
            origin = (2, name)
            nonce = body[4:16]
            plain = self.request2.decrypt(nonce, body[16:], b"X04G-REQ-2|" + name)
            encryptor = self.response2
            response_aad = b"X04G-RES-2|" + name + b"|" + nonce
        else:
            name = host.lower()
            if name != self.legacy_host and name not in LOCAL_V1:
                raise ValueError("Host")
            origin = (1, name)
            nonce = body[:12]
            plain = self.request.decrypt(nonce, body[12:], b"X04G-REQ-1")
            encryptor = self.response
            response_aad = b"X04G-RES-1" + nonce
        record = json.loads(plain.decode("utf-8"))
        if (not isinstance(record, dict) or set(record) != {"time", "frame"}
                or type(record["time"]) is not int or not isinstance(record["frame"], str)):
            raise ValueError("Fields")
        frame = base64.b64decode(record["frame"], validate=True)
        seq, cmd = packet(frame)
        now = int(time.time())
        if abs(now - record["time"]) > SKEW:
            result = {"error": "clock"}
        elif not self.replay.reserve(nonce, now):
            result = {"error": "duplicate"}
        elif not self.rate.admit():
            result = {"error": "busy"}
        else:
            result = self.exchange(frame, seq, cmd, origin)
        iv = os.urandom(12)
        encoded = json.dumps(result, separators=(",", ":")).encode("utf-8")
        return iv + encryptor.encrypt(iv, encoded, response_aad)


def http_body(sock):
    """Parse just one bounded fixed-length POST. Connections are never reused."""
    end = time.monotonic() + 5
    buf = bytearray()
    while b"\r\n\r\n" not in buf:
        if len(buf) >= 16384:
            raise ValueError("Headers too large")
        buf.extend(recv(sock, min(4096, 16384 - len(buf)), end))
    raw, _, body = bytes(buf).partition(b"\r\n\r\n")
    lines = raw.split(b"\r\n")
    if lines[0] != b"POST /v1/l20 HTTP/1.1" or len(lines) > 100:
        raise ValueError("Not found")
    headers = {}
    for line in lines[1:]:
        name, sep, value = line.partition(b":")
        name = name.lower()
        if (not sep or not re.fullmatch(rb"[a-z0-9_-]+", name)
                or not re.fullmatch(rb"[\x20-\x7e\t]*", value)
                or name in (b"transfer-encoding", b"upgrade", b"expect", b"content-encoding")):
            raise ValueError("Header")
        if name in (b"host", b"content-length", b"content-type"):
            if name in headers:
                raise ValueError("Duplicate header")
            # A single HTTP field separator is optional. All other whitespace
            # in the authority is rejected rather than silently changing it.
            headers[name] = (value.removeprefix(b" ") if name == b"host" else value.strip()).lower()
    if (not headers.get(b"host")
            or headers.get(b"content-type") != b"application/octet-stream"
            or not re.fullmatch(rb"[1-9][0-9]{1,4}", headers.get(b"content-length", b""))):
        raise ValueError("Headers")
    count = int(headers[b"content-length"])
    if not 28 < count <= MAX_HTTP or count < len(body):
        raise ValueError("Length")
    # Never substitute Forwarded, X-Forwarded-Host or other proxy metadata.
    return body + read_exact(sock, count - len(body), end), headers[b"host"]


class Handler(socketserver.BaseRequestHandler):
    def handle(self):
        try:
            body = self.server.relay.respond(*http_body(self.request))
            status = b"200 OK"
        except (OSError, EOFError, ValueError, InvalidTag, RecursionError, sqlite3.Error):
            status, body = b"404 Not Found", b""
        self.request.settimeout(2)
        self.request.sendall(
            b"HTTP/1.1 " + status + b"\r\nConnection: close\r\n"
            b"Cache-Control: no-store, private\r\nContent-Type: application/octet-stream\r\n"
            b"Content-Length: " + str(len(body)).encode("ascii") + b"\r\n\r\n" + body)


class Server(socketserver.ThreadingMixIn, socketserver.TCPServer):
    allow_reuse_address = True
    daemon_threads = True

    def __init__(self, relay):
        self.relay = relay
        self.slots = threading.BoundedSemaphore(12)
        self.rate = Window(40, 1)
        super().__init__(LISTEN, Handler)

    def process_request(self, request, client_address):
        if not self.rate.admit() or not self.slots.acquire(blocking=False):
            self.shutdown_request(request)
            return
        try:
            super().process_request(request, client_address)
        except Exception:
            self.slots.release()
            raise

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self.slots.release()

    def handle_error(self, request, client_address):
        # No headers, packets or exception details in the journal.
        pass


if __name__ == "__main__":
    os.umask(0o077)
    try:
        bridge = Relay(load_config(DATA / "config.json"), DATA / "replay.sqlite3")
        with Server(bridge) as listener:
            listener.serve_forever()
    except Exception:
        raise SystemExit("X04G could not start. Check configuration, permissions and port.") from None
