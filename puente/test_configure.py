"""Synthetic configuration tests. No terminal, credentials or sockets required."""
import getpass
import io
import json
import os
from pathlib import Path
import stat
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch
import warnings

import configure


ID = "demo-device"
KEY = b"0" * 16
IP = "192.168.0.42"
MAC = "02:00:00:00:00:AB"
HOST = "control.example"


def make():
    destination = configure.target(configure.DEFAULT, IP, MAC, HOST.upper())
    return configure.profile(destination, ID, KEY)


class TestConfiguration(unittest.TestCase):
    def test_known_synthetic_v1_and_v2_vectors(self):
        config = make()
        self.assertEqual(config, {
            "ip": IP, "mac": MAC.lower(), "legacy_host": HOST,
            "request": "f21eea9015fa64693428b11660de609d239691548f900bd037c1e670597ba53b",
            "response": "a0e152b57ab71321b2e1e892629aeeafeece3fddb082c39e1fb71eb5b99aff11",
            "request2": "ad208c701ec068cb204c0a10781132ef228669b0329424cd149d7b883710ba60",
            "response2": "26d2a38a84a3a333056104bfbaf4b5477fabcc325328ccd20215de213e4a9810",
        })
        self.assertNotIn(ID, json.dumps(config))
        self.assertNotIn(KEY.decode(), json.dumps(config))

    def test_second_domain_only_changes_legacy_keys(self):
        other = configure.target(configure.DEFAULT, IP, MAC, "second.test")
        alt = configure.profile(other, ID, KEY)
        standard = make()
        for direction in ("request", "response"):
            self.assertNotEqual(alt[direction], standard[direction])
            self.assertEqual(alt[direction + "2"], standard[direction + "2"])

    def test_other_rfc1918_networks(self):
        for cidr, ip in (("10.9.16.0/20", "10.9.19.10"),
                         ("172.31.8.0/30", "172.31.8.1"),
                         ("192.168.12.0/24", "192.168.12.42")):
            config = configure.target(cidr, ip, MAC, HOST)
            self.assertEqual(config["network"], cidr)
            self.assertEqual(config["ip"], ip)

    def test_reject_off_lan_and_ambiguous_addresses(self):
        bad = (("192.168.0.1/24", IP), ("192.168.0.0/255.255.255.0", IP),
               (configure.DEFAULT, "192.168.0.0"), (configure.DEFAULT, "192.168.0.255"),
               (configure.DEFAULT, "192.168.1.5"), (configure.DEFAULT, "192.168.0.042"),
               ("10.0.0.0/31", "10.0.0.1"), ("10.0.0.1/32", "10.0.0.1"),
               ("0.0.0.0/0", IP), ("172.16.0.0/11", "172.17.0.1"),
               ("169.254.0.0/16", "169.254.1.1"), ("127.0.0.0/8", "127.0.0.1"),
               ("203.0.113.0/24", "203.0.113.1"), ("fc00::/7", "fc00::1"))
        for cidr, ip in bad:
            with self.subTest(cidr=cidr, ip=ip), self.assertRaises(ValueError):
                configure.target(cidr, ip, MAC, HOST)

    def test_bad_device_and_host(self):
        for mac in ("00:00:00:00:00:00", "01:00:00:00:00:01", "not-a-mac"):
            with self.assertRaises(ValueError):
                configure.target(configure.DEFAULT, IP, mac, HOST)
        for host in ("localhost", "10.0.0.1", "https://control.example", "x.local", "x.home.arpa",
                     "x.example:443", "user@control.test", "x.example/path", "non.ascií", "x-.test"):
            with self.assertRaises(ValueError):
                configure.target(configure.DEFAULT, IP, MAC, host)
        for device_id, key in (("", KEY), ("space in id", KEY), ("x" * 129, KEY),
                               (ID, b"short"), (ID, KEY + b"x")):
            with self.assertRaises(ValueError):
                configure.profile(configure.target(configure.DEFAULT, IP, MAC, HOST), device_id, key)

    def test_hidden_prompts(self):
        with patch("builtins.input", side_effect=["", IP, MAC, HOST]), \
                patch.object(getpass, "getpass", side_effect=[ID, KEY.decode(), KEY.decode()]) as hidden:
            self.assertEqual(configure.prompt(), make())
            self.assertEqual(hidden.call_count, 3)
        with patch("builtins.input", side_effect=["", IP, MAC, HOST]), \
                patch.object(getpass, "getpass", side_effect=[ID, KEY.decode(), "different"]):
            with self.assertRaises(ValueError):
                configure.prompt()
        def fallback(_):
            warnings.warn("Echo enabled", getpass.GetPassWarning)
        with patch("builtins.input", side_effect=["", IP, MAC, HOST]), \
                patch.object(getpass, "getpass", side_effect=fallback):
            with self.assertRaises(getpass.GetPassWarning):
                configure.prompt()

    def test_refuse_cli_arguments_and_redirected_input(self):
        for args, terminal in ((["configure.py", "hidden"], True), (["configure.py"], False)):
            with patch.object(configure, "sys") as env, patch.object(configure, "install") as run:
                env.argv, env.platform, env.stderr = args, "linux", io.StringIO()
                env.stdin.isatty.return_value = terminal
                self.assertEqual(configure.main(), 2)
                run.assert_not_called()
                self.assertNotIn("hidden", env.stderr.getvalue())

    def test_private_directory_checks_and_existing_file(self):
        for uid, mode in ((7, 0o700), (8, 0o755), (8, 0o700)):
            with patch.object(configure, "os") as api, patch.object(configure, "prompt") as prompt:
                api.getuid.return_value = 8
                api.fstat.return_value = SimpleNamespace(st_uid=uid, st_mode=mode)
                error = FileExistsError if uid == 8 and mode == 0o700 else ValueError
                with self.assertRaises(error):
                    configure.install(Mock())
                prompt.assert_not_called()
                api.close.assert_called_once()
                api.link.assert_not_called()
                api.unlink.assert_not_called()

    def test_publish_never_replaces_and_cleans_up_staging_file(self):
        for conflict in (True, False):
            with patch.object(configure, "os") as api:
                api.O_WRONLY, api.O_CREAT, api.O_EXCL, api.O_NOFOLLOW = 1, 2, 4, 8
                api.open.return_value = 11
                if conflict:
                    api.link.side_effect = FileExistsError()
                    with self.assertRaises(FileExistsError):
                        configure.store(9, make())
                else:
                    configure.store(9, make())
                    api.fsync.assert_called_with(9)
                temp = api.open.call_args.args[0]
                self.assertNotEqual(temp, configure.FILENAME)
                api.open.assert_called_once_with(temp, 15, 0o600, dir_fd=9)
                api.link.assert_called_once_with(temp, configure.FILENAME, src_dir_fd=9,
                                                 dst_dir_fd=9, follow_symlinks=False)
                api.unlink.assert_called_once_with(temp, dir_fd=9)

    @unittest.skipUnless(os.name == "posix", "POSIX permissions require a POSIX filesystem")
    def test_real_permissions_and_symlinks_in_sandbox(self):
        with tempfile.TemporaryDirectory() as temp, patch.object(configure, "prompt", return_value=make()):
            directory = Path(temp) / "bridge"
            config = directory / configure.FILENAME
            configure.install(directory)
            self.assertEqual(stat.S_IMODE(directory.stat().st_mode), 0o700)
            self.assertEqual(stat.S_IMODE(config.stat().st_mode), 0o600)
            self.assertEqual(json.loads(config.read_text()), make())
            with self.assertRaises(FileExistsError):
                configure.install(directory)
            alias = Path(temp) / "alias"
            alias.symlink_to(directory, target_is_directory=True)
            with self.assertRaises(OSError):
                configure.install(alias)
            self.assertEqual(list(directory.iterdir()), [config])


if __name__ == "__main__":
    unittest.main()
