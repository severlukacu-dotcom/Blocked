"""Exercise the same C implementation as the packet tunnel, without network access."""
import ctypes as c
import os
from pathlib import Path
import random
import socket
import struct
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
DOMAINS = (ROOT / "Shared/domains.txt").read_text().splitlines()
temp = tempfile.TemporaryDirectory()
lib = Path(temp.name) / "packets.so"
subprocess.run([os.getenv("CC", "cc"), "-dynamiclib" if sys.platform == "darwin" else "-shared",
                "-fPIC", "-O2", "-std=c11", "-Wall", "-Wextra", "-Werror",
                str(ROOT / "Tunnel/DNSPacket.c"), "-o", str(lib)], check=True)
dns = c.CDLL(str(lib))
ptr, size, string = c.c_void_p, c.c_size_t, c.c_char_p
dns.qc_parse.argtypes = [string, size, ptr]
dns.qc_hostname.argtypes = [ptr]
dns.qc_hostname.restype = string
dns.qc_matches.argtypes = [string, string, c.c_int]
dns.qc_belongs.argtypes = [string, string]
dns.qc_reply.argtypes = [string, size, c.c_uint, string, size, ptr, size]
dns.qc_reply.restype = size
dns.qc_clean_query.argtypes = [string, size, ptr, size]
dns.qc_clean_query.restype = size

def datagram(host, kind=1, edns=False):
    wire = b"".join(bytes([len(x)]) + x.encode() for x in host.split(".")) + b"\0"
    opt = b"\0\0\x29\x10\0\0\0\0\0\0\0" if edns else b""
    msg = struct.pack("!6H", 4711, 0x0100, 1, 0, 0, int(edns)) + wire + struct.pack("!HH", kind, 1) + opt
    ip = struct.pack("!BBHHHBBH4s4s", 0x45, 0, len(msg)+28, 27, 0x4000, 64, 17, 0,
                     socket.inet_aton("192.0.2.2"), socket.inet_aton("192.0.2.53"))
    return ip + struct.pack("!4H", 52225, 53, len(msg)+8, 0) + msg

def checksum(data):
    if len(data) & 1:
        data += b"\0"
    s = sum(i for (i,) in struct.iter_unpack("!H", data))
    while s >> 16:
        s = (s >> 16) + (s & 65535)
    return s

def parse(packet):
    info = c.create_string_buffer(512)
    if dns.qc_parse(packet, len(packet), info):
        return dns.qc_hostname(info)

def reply(packet, answer=None, limit=4096, rc=3):
    out = c.create_string_buffer(limit)
    n = dns.qc_reply(packet, len(packet), rc, answer, len(answer or b""), out, limit)
    return out.raw[:n]

class PacketTests(unittest.TestCase):
    def test_single_group_screen(self):
        screen = (ROOT / "App/QCShieldApp.swift").read_text()
        self.assertEqual(screen.count("Toggle("), 1)
        self.assertIn("Text(Policy.title)", screen)
        for name in DOMAINS:
            self.assertNotIn(name, screen)
        for old in ("domainRow(", "Policy.all", "manager.policy", "Chọn hết", "Bỏ chọn"):
            self.assertNotIn(old, screen)

    def test_exact_list(self):
        self.assertEqual(DOMAINS, [
            "push.apple.com", "api.push.apple.com", "api.development.push.apple.com",
            "fmipmobile.icloud.com", "fmip.icloud.com", "gs.apple.com", "identity.apple.com",
            "setup.icloud.com", "appleid.apple.com", "ax.init.itunes.apple.com", "icloud.com"
        ])
        for host in DOMAINS:
            rule = host.encode()
            self.assertEqual(parse(datagram(host.upper())), rule)
            self.assertTrue(dns.qc_matches(rule, rule, 0))
            self.assertFalse(dns.qc_matches(b"x." + rule, rule, 0))
            self.assertTrue(dns.qc_matches(b"x." + rule, rule, 1))
            self.assertFalse(dns.qc_matches(b"x" + rule, rule, 1))
            self.assertFalse(dns.qc_matches(rule + b".example", rule, 1))

    def test_block_A_AAAA_HTTPS(self):
        for name in DOMAINS:
            for kind in [1, 28, 65]:
                p = datagram(name, kind, edns=True)
                a = reply(p)
                self.assertEqual(struct.unpack("!H", a[2:4])[0], len(a))
                self.assertEqual(a[12:20], p[16:20] + p[12:16])
                self.assertEqual(struct.unpack("!3H", a[20:26]), (53, 52225, len(a)-20))
                self.assertEqual(checksum(a[:20]), 65535)
                self.assertEqual(checksum(a[12:20]+b"\0\x11"+a[24:26]+a[20:]), 65535)
                self.assertEqual(a[28:40], struct.pack("!6H",4711,0x8183,1,0,0,0))
                self.assertEqual(a[40:], p[40:-11])
                self.assertFalse(reply(p, limit=len(a)-1))
                self.assertEqual(reply(p, rc=2)[31], 0x82)

    def test_clean_forward_and_validate(self):
        p = datagram("www.icloud.com", edns=True)
        buf = c.create_string_buffer(512)
        n = dns.qc_clean_query(p, len(p), buf, 512)
        self.assertEqual(buf.raw[:n], b"\0\0" + datagram("www.icloud.com")[30:])
        answer = b"\0\0\x81\x80" + buf.raw[4:n]
        self.assertEqual(reply(p, answer)[28:], p[28:30] + answer[2:])
        self.assertFalse(reply(p, answer.replace(b"www", b"aaa")))
        self.assertFalse(reply(p, b"\0\x01" + answer[2:]))
        self.assertFalse(reply(p, answer[:-4]+b"\0\x1c\0\1"))
        self.assertFalse(reply(p, answer[:12]))
        self.assertFalse(reply(p, buf.raw[:n]))
        self.assertFalse(dns.qc_clean_query(p, len(p), buf, 8))

    def test_reject_bad_packets(self):
        p = datagram("appleid.apple.com")
        for i in range(len(p)):
            self.assertFalse(parse(p[:i]))
        for pos, bad in [(0,0x65),(0,0x4f),(6,0x20),(9,6),(19,54),(23,54),
                         (25,0),(30,129),(33,2),(40,192),(40,64),(41,0),(42,46)]:
            self.assertFalse(parse(p[:pos]+bytes([bad])+p[pos+1:]))
        self.assertFalse(parse(datagram("a"*64+".example")))
        self.assertFalse(parse(datagram(".".join(["b"*63]*4))))
        self.assertTrue(parse(datagram(".".join(["x"*63]*3+["a"*61]))))

    def test_mutations(self):
        r = random.Random(17)
        seed = datagram("fmipmobile.icloud.com", edns=True)
        for _ in range(3000):
            b = bytearray(seed)
            for _ in range(r.randrange(1, 6)):
                b[r.randrange(len(b))] = r.randrange(256)
            data = bytes(b)
            self.assertEqual(bool(parse(data)), bool(reply(data)))

if __name__ == "__main__":
    unittest.main(verbosity=2)
