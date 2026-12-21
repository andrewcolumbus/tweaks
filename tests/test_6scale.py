"""Tests 6Scale's daemon on a Mac.

UnitTest always runs. NetworkTest builds a private tailnet from Headscale and an official tailscaled,
and needs both programs: set SIXSCALE_HEADSCALE and SIXSCALE_TAILSCALED to their paths. The tailscale
command must be next to tailscaled. Nothing here touches this Mac's own network or Tailscale.
"""

import ipaddress
import json
import os
import re
import shutil
import signal
import socket
import struct
import subprocess
import tempfile
import threading
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HEADSCALE, TAILSCALED = os.environ.get("SIXSCALE_HEADSCALE"), os.environ.get("SIXSCALE_TAILSCALED")
MAGIC = "100.100.100.100"


def setUpModule():
    global BUILD, build_dir
    if not (ROOT / "6Scale/vendor/mbedtls/library").is_dir():
        raise unittest.SkipTest("run 6Scale/fetch-mbedtls.sh first")
    build_dir = tempfile.TemporaryDirectory()
    BUILD = Path(os.environ.get("SIXSCALE_BUILD", build_dir.name))
    subprocess.run(
        ["gmake", "-s", "-j8", "-f", ROOT / "6Scale/host.mk", f"OUT={BUILD}", "SAN=-fsanitize=address,undefined"],
        check=True,
    )


def tearDownModule():
    build_dir.cleanup()


class UnitTest(unittest.TestCase):
    def test_crypto_filter_and_dns(self):
        result = subprocess.run([BUILD / "unit"], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


def checksum(data):
    if len(data) % 2:
        data += b"\0"
    total = sum(struct.unpack(f"!{len(data) // 2}H", data))
    while total >> 16:
        total = (total & 0xFFFF) + (total >> 16)
    return ~total & 0xFFFF


def ip_packet(src, dst, proto, body):
    head = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(body), 1, 0, 64, proto, 0, socket.inet_aton(src), socket.inet_aton(dst))
    return head[:10] + struct.pack("!H", checksum(head)) + head[12:] + body


def with_checksum(src, dst, proto, body, at):
    pseudo = socket.inet_aton(src) + socket.inet_aton(dst) + struct.pack("!HH", proto, len(body))
    return body[:at] + struct.pack("!H", checksum(pseudo + body)) + body[at + 2 :]


def udp(src, sport, dst, dport, data):
    return ip_packet(src, dst, 17, with_checksum(src, dst, 17, struct.pack("!HHHH", sport, dport, 8 + len(data), 0) + data, 6))


def tcp(src, sport, dst, dport, flags, seq=1, ack=0):
    return ip_packet(src, dst, 6, with_checksum(src, dst, 6, struct.pack("!HHIIBBHHH", sport, dport, seq, ack, 0x50, flags, 65535, 0, 0), 16))


def ping(src, dst, seq, size=56):
    body = struct.pack("!BBHHH", 8, 0, 0, 66, seq) + bytes(size)
    return ip_packet(src, dst, 1, body[:2] + struct.pack("!H", checksum(body)) + body[4:])


def dns_question(name, kind=1):
    labels = b"".join(bytes([len(p)]) + p.encode() for p in name.split("."))
    return struct.pack("!HHHHHH", 0x1234, 0x0100, 1, 0, 0, 0) + labels + b"\0" + struct.pack("!HH", kind, 1)


def free_port(kind=socket.SOCK_STREAM):
    with socket.socket(socket.AF_INET, kind) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def wait_for(what, check, seconds=30):
    end = time.time() + seconds
    while time.time() < end:
        value = check()
        if value:
            return value
        time.sleep(0.2)
    raise AssertionError(f"timed out: {what}")


class Phone:
    """6scaled, with this test in place of the phone's own network stack."""

    def __init__(self, folder, name, dns_port=53):
        self.dir = Path(folder) / name
        self.dir.mkdir()
        self.name = name
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
        self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 1 << 20)
        self.sock.bind(str(self.dir / "tun.phone"))
        self.env = dict(
            os.environ,
            SIXSCALE_TEST_DIR=str(self.dir),
            SIXSCALE_STATE=str(self.dir / "state/state.json"),
            SIXSCALE_SOCKET=str(self.dir / "ipc"),
            SIXSCALE_DERP_HTTP="1",
            SIXSCALE_DNS_PORT=str(dns_port),
            UBSAN_OPTIONS="halt_on_error=1",
        )
        self.start()

    def start(self):
        self.log = open(self.dir / "log", "a")
        self.process = subprocess.Popen([BUILD / "6scaled", "daemon"], env=self.env, stderr=self.log)
        wait_for("the daemon's socket", lambda: (self.dir / "ipc").exists() and self.process.poll() is None)

    def stop(self):
        self.process.send_signal(signal.SIGTERM)
        self.process.wait()
        self.log.close()

    def close(self):
        self.stop()
        self.sock.close()

    def run(self, *args):
        return subprocess.run([BUILD / "6scaled", *args], env=self.env, capture_output=True, text=True, timeout=60)

    def status(self):
        return json.loads(self.run("json").stdout)

    def peer(self, name):
        return next((p for p in self.status().get("peers", []) if p["name"] == name), None)

    def send(self, packet):
        self.sock.sendto(packet, str(self.dir / "tun.daemon"))

    def receive(self, wanted, seconds=5):
        end = time.time() + seconds
        while time.time() < end:
            self.sock.settimeout(max(0.01, end - time.time()))
            try:
                packet = self.sock.recv(2048)
            except TimeoutError:
                return None
            if wanted(packet):
                return packet
        return None

    def ask(self, name, kind=1):
        """Asks MagicDNS. Returns the reply's code and its addresses."""
        self.send(udp(self.ip, 5353, MAGIC, 53, dns_question(name, kind)))
        reply = self.receive(lambda p: p[9] == 17 and p[12:16] == socket.inet_aton(MAGIC))
        if reply is None:
            return None
        pseudo = reply[12:20] + struct.pack("!HH", 17, len(reply) - 20)
        assert checksum(reply[:20]) == 0 and checksum(pseudo + reply[20:]) == 0, "bad checksum"
        data = reply[28:]
        assert data[:2] == b"\x12\x34", "wrong question"
        code, count = data[3] & 15, struct.unpack("!H", data[6:8])[0]
        return code, [socket.inet_ntoa(data[len(data) - 4 - 16 * i :][:4]) for i in range(count)][::-1]

    def answers_ping(self, dst, seq, seconds=5, size=56):
        self.send(ping(self.ip, dst, seq, size))
        return self.receive(
            lambda p: p[9] == 1 and p[20] == 0 and p[12:16] == socket.inet_aton(dst) and p[26:28] == struct.pack("!H", seq) and len(p) == 28 + size,
            seconds,
        )


CONFIG = """
server_url: http://127.0.0.1:{port}
listen_addr: 127.0.0.1:{port}
metrics_listen_addr: 127.0.0.1:{metrics}
grpc_listen_addr: 127.0.0.1:{grpc}
grpc_allow_insecure: false
noise: {{private_key_path: {dir}/noise.key}}
prefixes: {{v4: 100.64.0.0/10, v6: "fd7a:115c:a1e0::/48", allocation: sequential}}
derp:
  server:
    enabled: true
    region_id: 999
    region_code: local
    region_name: Local
    verify_clients: false
    stun_listen_addr: 127.0.0.1:{stun}
    private_key_path: {dir}/derp.key
    automatically_add_embedded_derp_region: true
    ipv4: 127.0.0.1
  urls: []
  paths: []
  auto_update_enabled: false
disable_check_updates: true
database: {{type: sqlite, sqlite: {{path: {dir}/db.sqlite, write_ahead_log: true}}}}
log: {{level: info}}
policy: {{mode: file, path: {dir}/policy.json}}
dns:
  magic_dns: true
  base_domain: tail.test
  override_local_dns: false
  nameservers: {{global: [], split: {{corp.test: [127.0.0.1]}}}}
  extra_records: [{{name: wiki.tail.test, type: A, value: 100.64.0.77}}]
unix_socket: {dir}/hs.sock
unix_socket_permission: "0700"
"""

# Only port 7000 on the phones is open to others.
POLICY = {"acls": [
    {"action": "accept", "src": ["*"], "dst": ["*:7000"]},
    {"action": "accept", "src": ["phones@"], "dst": ["servers@:*"]},
]}


class NetworkCase(unittest.TestCase):
    """A private tailnet with one official machine, "server", and one phone."""

    SERVER_ENV = {}

    @classmethod
    def setUpClass(cls):
        cls.dir = Path(tempfile.mkdtemp(prefix="6s", dir="/tmp"))  # short, because Unix socket paths are limited
        cls.children, cls.logs = [], []
        cls.port = free_port()
        (cls.dir / "config.yaml").write_text(
            CONFIG.format(port=cls.port, metrics=free_port(), grpc=free_port(), stun=free_port(socket.SOCK_DGRAM), dir=cls.dir)
        )
        (cls.dir / "policy.json").write_text(json.dumps({"acls": []}))
        cls.start_headscale()
        for user in ("phones", "servers"):
            cls.headscale("users", "create", user)
        cls.users = {u["name"]: u["id"] for u in json.loads(cls.headscale("users", "list", "-o", "json"))}
        cls.start_server()
        (cls.dir / "policy.json").write_text(json.dumps(POLICY))
        cls.server_process.send_signal(signal.SIGHUP)

        cls.company_dns = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)  # the server for corp.test
        cls.company_dns.bind(("127.0.0.1", 0))
        cls.company_dns.settimeout(5)
        cls.phone = Phone(cls.dir, "phone", cls.company_dns.getsockname()[1])
        cls.phone.run("up", "--server", f"http://127.0.0.1:{cls.port}", "--hostname", "phone", "--auth-key", cls.key("phones"))
        wait_for("the phone to join", lambda: cls.phone.status()["state"] == "on")
        cls.phone.ip = cls.phone.status()["ip"]
        cls.server_ip = wait_for("the phone to see the server", lambda: (cls.phone.peer("server") or {}).get("ip"))
        # A server that calls before the phone has announced its relay waits 5 seconds to try again.
        wait_for("the server to reach the phone", lambda: "pong" in cls.tailscale("ping", "--c=1", cls.phone.ip).stdout)

    @classmethod
    def spawn(cls, command, log, env=None):
        cls.logs.append(open(cls.dir / log, "a"))
        return subprocess.Popen(command, env=env, stdout=cls.logs[-1], stderr=subprocess.STDOUT)

    @classmethod
    def start_headscale(cls):
        cls.server_process = cls.spawn([HEADSCALE, "-c", cls.dir / "config.yaml", "serve"], "hs.log")
        wait_for("Headscale", lambda: (cls.dir / "hs.sock").exists())
        time.sleep(1)

    @classmethod
    def headscale(cls, *args):
        return subprocess.run([HEADSCALE, "-c", cls.dir / "config.yaml", *args], check=True, capture_output=True, text=True).stdout

    @classmethod
    def key(cls, user):
        out = json.loads(cls.headscale("preauthkeys", "create", "--user", str(cls.users[user]), "--reusable", "-o", "json"))
        return out["key"]

    @classmethod
    def start_server(cls):
        (cls.dir / "ts").mkdir()
        env = dict(os.environ, TS_NO_LOGS_NO_SUPPORT="true", TS_DEBUG_USE_DERP_HTTP="true", **cls.SERVER_ENV)
        command = [TAILSCALED, "--tun=userspace-networking", f"--socket={cls.dir}/ts.sock", f"--statedir={cls.dir}/ts", "--port=0"]
        cls.children.append(cls.spawn(command, "ts.log", env))
        wait_for("tailscaled", lambda: (cls.dir / "ts.sock").exists())
        cls.tailscale("up", f"--login-server=http://127.0.0.1:{cls.port}", f"--authkey={cls.key('servers')}", "--hostname=server", check=True)

    @classmethod
    def tailscale(cls, *args, check=False):
        command = [Path(TAILSCALED).with_name("tailscale"), f"--socket={cls.dir}/ts.sock", *args]
        return subprocess.run(command, check=check, capture_output=True, text=True, timeout=40)

    @classmethod
    def tearDownClass(cls):
        cls.phone.close()
        cls.company_dns.close()
        for child in [*cls.children, cls.server_process]:
            child.terminate()
            child.wait()
        for log in cls.logs:
            log.close()
        if os.environ.get("SIXSCALE_KEEP"):
            print("kept", cls.dir)
        else:
            shutil.rmtree(cls.dir)


@unittest.skipUnless(HEADSCALE and TAILSCALED, "needs SIXSCALE_HEADSCALE and SIXSCALE_TAILSCALED")
class RelayTest(NetworkCase):
    SERVER_ENV = {"TS_DEBUG_NEVER_DIRECT_UDP": "true"}

    def test_everything_through_the_relay(self):
        for seq, size in enumerate((0, 56, 1000, 1252) * 4, 1):
            self.assertIsNotNone(self.phone.answers_ping(self.server_ip, seq, size=size), f"{size} bytes")
        self.assertNotIn("direct", self.phone.run("ping", "server").stdout)
        self.assertNotIn("direct", self.phone.peer("server")["path"])


@unittest.skipUnless(HEADSCALE and TAILSCALED, "needs SIXSCALE_HEADSCALE and SIXSCALE_TAILSCALED")
class NetworkTest(NetworkCase):
    def test_ping_through_tunnel(self):
        for seq in range(1, 20):
            self.assertIsNotNone(self.phone.answers_ping(self.server_ip, seq), f"no answer to ping {seq}")

    def test_large_packets(self):
        for seq, size in enumerate((0, 1, 15, 16, 17, 1000, 1252), 100):
            self.assertIsNotNone(self.phone.answers_ping(self.server_ip, seq, size=size), f"{size} bytes")

    def test_finds_direct_path(self):
        wait_for("a direct path", lambda: "direct" in self.phone.run("ping", "server").stdout)
        self.assertIn("pong from phone", self.tailscale("ping", "--c=5", self.phone.ip).stdout)

    def test_magic_dns(self):
        self.assertEqual((self.phone.dir / "dns").read_text().split(), ["tail.test", "corp.test"])
        self.assertEqual(self.phone.ask("server.tail.test"), (0, [self.server_ip]))
        self.assertEqual(self.phone.ask("SERVER.tail.test"), (0, [self.server_ip]))
        self.assertEqual(self.phone.ask("phone.tail.test"), (0, [self.phone.ip]))
        self.assertEqual(self.phone.ask("wiki.tail.test"), (0, ["100.64.0.77"]))
        self.assertEqual(self.phone.ask("server.tail.test", 28), (0, []))
        self.assertEqual(self.phone.ask("nobody.tail.test")[0], 3)

    def test_dns_goes_to_the_server_for_that_domain(self):
        def answer():
            question, sender = self.company_dns.recvfrom(512)
            self.asked = question
            record = b"\xc0\x0c" + struct.pack("!HHIH", 1, 1, 60, 4) + socket.inet_aton("10.1.2.3")
            self.company_dns.sendto(question[:2] + struct.pack("!HHHHH", 0x8180, 1, 1, 0, 0) + question[12:] + record, sender)

        helper = threading.Thread(target=answer)
        helper.start()
        reply = self.phone.ask("db.corp.test")
        helper.join()
        self.assertEqual(reply, (0, ["10.1.2.3"]))
        self.assertEqual(self.asked[2:], dns_question("db.corp.test")[2:])

    def test_dns_switch(self):
        self.phone.run("dns", "off")
        self.assertEqual((self.phone.dir / "dns").read_text(), "")
        self.phone.run("dns", "on")
        self.assertIn("tail.test", (self.phone.dir / "dns").read_text())

    def test_routes(self):
        routes = (self.phone.dir / "routes").read_text().split("\n")
        self.assertIn(f"add {MAGIC}", routes)
        self.assertIn(f"add {self.server_ip}", routes)

    def connects(self, port):
        """Whether the server's connection to a port on the phone arrives there."""
        nc = subprocess.Popen(
            [Path(TAILSCALED).with_name("tailscale"), f"--socket={self.dir}/ts.sock", "nc", self.phone.ip, str(port)],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        arrived = self.phone.receive(lambda p: p[9] == 6 and p[22:24] == struct.pack("!H", port) and p[33] & 0x12 == 2, 4)
        nc.kill()
        nc.wait()
        return arrived is not None

    def test_access_rules(self):
        self.assertTrue(self.connects(7000))
        self.assertFalse(self.connects(22))

    def test_shields(self):
        self.phone.run("shields", "on")
        self.assertFalse(self.connects(7000))
        self.assertIsNotNone(self.phone.answers_ping(self.server_ip, 300))  # replies still arrive
        self.phone.run("shields", "off")
        self.assertTrue(self.connects(7000))

    def test_reconnects_when_server_restarts(self):
        self.server_process.terminate()
        self.server_process.wait()
        (self.dir / "hs.sock").unlink(missing_ok=True)
        self.assertIsNotNone(self.phone.answers_ping(self.server_ip, 400))  # existing peers keep working
        type(self).start_headscale()
        wait_for("the relay to come back", lambda: self.phone.status().get("relay_up"), 60)
        self.assertEqual(self.phone.status()["state"], "on")

    def test_restart_keeps_identity(self):
        before = self.phone.ip
        self.phone.stop()
        self.phone.start()
        wait_for("the phone to come back", lambda: self.phone.status()["state"] == "on" and self.phone.peer("server"))
        self.assertEqual(self.phone.status()["ip"], before)
        # The server trusts the old path for a few seconds, so the first try may be lost.
        wait_for("an answer after the restart", lambda: self.phone.answers_ping(self.server_ip, 500, 2), 20)

    def test_login_page_then_logout(self):
        phone = Phone(self.dir, "second")
        try:
            phone.run("up", "--server", f"http://127.0.0.1:{self.port}", "--hostname", "second")
            url = wait_for("a login page", lambda: phone.status().get("auth_url"))
            self.assertEqual(phone.status()["state"], "login")
            auth_id = re.search(r"register/(\S+)$", url).group(1)
            self.headscale("auth", "register", "--user", "phones", "--auth-id", auth_id)
            wait_for("the login to finish", lambda: phone.status()["state"] == "on")
            phone.ip = phone.status()["ip"]
            self.assertTrue(ipaddress.ip_address(phone.ip) in ipaddress.ip_network("100.64.0.0/10"))
            # The first phone hears about the second one, and MagicDNS learns its name.
            wait_for("the new name", lambda: self.phone.ask("second.tail.test") == (0, [phone.ip]))
            phone.run("logout")
            wait_for("the logout", lambda: phone.status()["state"] == "off")
            self.assertFalse(phone.status()["logged_in"])
            self.assertEqual((phone.dir / "dns").read_text(), "")
        finally:
            phone.close()


if __name__ == "__main__":
    unittest.main()
