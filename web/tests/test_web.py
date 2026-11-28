import http.client
from contextlib import closing
import json
import pathlib
import shutil
import socket
import subprocess
import sys
import threading
import time
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
import server

ROOT = pathlib.Path(__file__).resolve().parents[2]


class ValidationTests(unittest.TestCase):
    def test_combined_masks(self):
        self.assertEqual(server.press_command({"up": [3, 5], "down": [4, 8], "gesture": "short"}), "press 20 68 150")
        self.assertEqual(server.press_command({"up": list(range(1, 8)), "down": list(range(2, 9)), "gesture": "long"}), "press 127 127 3500")

    def test_invalid_inputs(self):
        for payload in ({}, {"up": [], "down": [], "gesture": "short"},
                        {"up": [8], "down": [], "gesture": "short"},
                        {"up": [], "down": [1], "gesture": "short"},
                        {"up": [True], "down": [], "gesture": "short"},
                        {"up": ["3; alarm 1"], "down": [], "gesture": "short"},
                        {"up": [3], "down": [], "gesture": "invalid"}):
            with self.subTest(payload=payload), self.assertRaises(ValueError):
                server.press_command(payload)


@unittest.skipUnless(shutil.which("tclsh"), "Tcl runtime unavailable")
class BridgeTests(unittest.TestCase):
    def setUp(self):
        self.process = subprocess.Popen([shutil.which("tclsh"), str(ROOT / "tb/mock_vio_web.tcl")], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        self.addCleanup(self.stop_bridge)
        for line in self.process.stdout:
            if line.startswith("READY "):
                self.port = int(line.split()[1])
                break
        else:
            self.fail("Mock bridge did not start")
        self.bridge = server.Bridge(self.port)

    def stop_bridge(self):
        self.process.terminate()
        self.process.wait(timeout=3)
        self.process.stdout.close()

    def test_decode_and_timed_short_release(self):
        snapshot = self.bridge.request()
        self.assertEqual([lift["floor"] for lift in snapshot["lifts"]], [3, 7])
        self.assertEqual([lift["pending"] for lift in snapshot["lifts"]], [0x84, 0x90])
        pressed = self.bridge.request("press 20 68 150")
        self.assertEqual((pressed["hall_up"], pressed["hall_down"], pressed["busy"]), (20, 68, 1))
        with self.assertRaisesRegex(server.BridgeError, "still active"):
            self.bridge.request("press 1 0 150")
        time.sleep(0.25)
        released = self.bridge.request()
        self.assertEqual((released["hall_up"], released["hall_down"], released["busy"]), (0, 0, 0))

    def test_long_hold_and_release(self):
        self.bridge.request("press 127 127 3500")
        time.sleep(0.2)
        self.assertEqual(self.bridge.request()["hall_up"], 127)
        time.sleep(3.4)
        snapshot = self.bridge.request()
        self.assertEqual((snapshot["hall_up"], snapshot["hall_down"], snapshot["busy"]), (0, 0, 0))

    def test_disconnected_client_does_not_leave_buttons_pressed(self):
        with socket.create_connection(("127.0.0.1", self.port)) as client:
            client.sendall(b"press 4 64 150\n")
        time.sleep(0.3)
        snapshot = self.bridge.request()
        self.assertEqual((snapshot["hall_up"], snapshot["hall_down"], snapshot["busy"]), (0, 0, 0))

    def test_alarm_release_does_not_clear_latch(self):
        self.assertEqual(self.bridge.request("alarm 1")["alarm"], 1)
        snapshot = self.bridge.request("alarm 0")
        self.assertEqual((snapshot["vio_alarm"], snapshot["alarm"]), (0, 1))
        with self.assertRaisesRegex(server.BridgeError, "Alarm active"):
            self.bridge.request("press 4 0 150")

    def test_invalid_commands_and_manual_release(self):
        for command in ("press 128 0 150", "press 1 0 1", "press 0 0 150", "eval exit", "status extra", "alarm 2", "{"):
            with self.subTest(command=command), self.assertRaises(server.BridgeError):
                self.bridge.request(command)
        self.bridge.request("press 1 64 3500")
        released = self.bridge.request("release")
        self.assertEqual((released["hall_up"], released["hall_down"]), (0, 0))
        time.sleep(0.1)
        self.assertEqual(self.bridge.request()["busy"], 0)

    def test_http_and_origin_checks(self):
        http_server = server.create_server(0, self.port)
        thread = threading.Thread(target=http_server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(http_server.server_close)
        self.addCleanup(http_server.shutdown)
        port = http_server.server_port

        def request(method, path, body=None, headers=None):
            with closing(http.client.HTTPConnection("127.0.0.1", port, timeout=5)) as client:
                client.request(method, path, body, headers or {})
                response = client.getresponse()
                return response.status, response.read()

        status, body = request("GET", "/")
        self.assertEqual(status, 200)
        self.assertIn("双梯控制台", body.decode())
        status, body = request("GET", "/api/status")
        self.assertTrue(json.loads(body)["connected"])
        status, body = request("POST", "/api/press", json.dumps({"up": [3, 5], "down": [4, 8], "gesture": "short"}), {"Content-Type": "application/json"})
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body)["hall_down"], 68)
        self.assertEqual(request("POST", "/api/alarm", '{"active":true}', {"Content-Type": "application/json", "Origin": "http://unrelated.invalid"})[0], 403)
        self.assertEqual(request("GET", "/api/status", headers={"Host": "unrelated.invalid"})[0], 403)
        self.assertEqual(request("POST", "/api/press", '{', {"Content-Type": "application/json"})[0], 400)
        self.assertEqual(request("GET", "/../server.py")[0], 404)


if __name__ == "__main__":
    unittest.main()
