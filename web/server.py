#!/usr/bin/env python3
"""Local browser control for the bridge sourced in Vivado Hardware Manager."""
import argparse
import json
import pathlib
import socket
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

STATIC = pathlib.Path(__file__).resolve().parent / "static"
FIELDS = ("alarm", "ghost", "floors", "directions", "states", "cars", "ups", "downs",
          "stable_keys", "hall_up", "hall_down", "vio_alarm", "busy", "remaining_ms")


class BridgeError(Exception):
    pass


class Bridge:
    def __init__(self, port=8766):
        self.port = port
        self.lock = threading.Lock()

    def request(self, command="status"):
        with self.lock:
            try:
                with socket.create_connection(("127.0.0.1", self.port), timeout=4) as connection:
                    connection.sendall((command + "\n").encode())
                    with connection.makefile("rb") as stream:
                        response = stream.readline(8193)
                if len(response) > 8192 or not response.endswith(b"\n"):
                    raise BridgeError("桥接响应不完整，请检查 Vivado 连接。")
                words = response.decode().strip().split()
                if words and words[0] == "ERR":
                    raise BridgeError(bytes.fromhex(words[1]).decode())
                if len(words) != len(FIELDS) + 2 or words[0] != "OK":
                    raise BridgeError("桥接协议不匹配，请重新加载桥接脚本。")
                snapshot = dict(zip(FIELDS, map(int, words[1:-1])))
                snapshot["bridge_error"] = "" if words[-1] == "-" else bytes.fromhex(words[-1]).decode()
            except (OSError, ValueError, IndexError) as error:
                raise BridgeError("未连接 Vivado 桥接，请在 Hardware Manager 中加载 vio_web_bridge.tcl。") from error
        snapshot.update(connected=True, sampled_at=time.time())
        snapshot["lifts"] = []
        for car in range(2):
            shift = car * 8
            cabin = (snapshot["cars"] >> shift) & 255
            upward = (snapshot["ups"] >> shift) & 255
            downward = (snapshot["downs"] >> shift) & 255
            snapshot["lifts"].append({
                "floor": ((snapshot["floors"] >> (car * 3)) & 7) + 1,
                "state": (snapshot["states"] >> (car * 3)) & 7,
                "direction": (snapshot["directions"] >> (car * 2)) & 3,
                "cabin": cabin, "up": upward, "down": downward,
                "pending": cabin | upward | downward,
            })
        return snapshot


def press_command(payload):
    if set(payload) != {"up", "down", "gesture"}:
        raise ValueError("请选择上下行楼层及操作类型。")
    masks = []
    for name, first, last in (("up", 1, 7), ("down", 2, 8)):
        floors = payload[name]
        if not isinstance(floors, list) or len(floors) > 7:
            raise ValueError("楼层必须是合法列表。")
        mask = 0
        for floor in floors:
            if type(floor) is not int or not first <= floor <= last:
                raise ValueError("上行支持 1～7 楼，下行支持 2～8 楼。")
            mask |= 1 << (floor - first)
        masks.append(mask)
    if not any(masks):
        raise ValueError("请至少选择一个外呼按钮。")
    if payload["gesture"] not in ("short", "long"):
        raise ValueError("操作类型必须是 short 或 long。")
    duration = 150 if payload["gesture"] == "short" else 3500
    return f"press {masks[0]} {masks[1]} {duration}"


class Handler(BaseHTTPRequestHandler):
    def log_message(self, message, *args):
        if args and str(args[1]) != "200":
            super().log_message(message, *args)

    def allowed_host(self):
        port = self.server.server_port
        return self.headers.get("Host") in (f"127.0.0.1:{port}", f"localhost:{port}")

    def send_data(self, status, data, content_type="application/json; charset=utf-8"):
        body = json.dumps(data, ensure_ascii=False).encode() if isinstance(data, dict) else data
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'self'; style-src 'self'; script-src 'self'; frame-ancestors 'none'")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if not self.allowed_host():
            return self.send_data(403, {"error": "只允许本机访问。"})
        if self.path == "/api/status":
            try:
                return self.send_data(200, self.server.bridge.request())
            except BridgeError as error:
                return self.send_data(200, {"connected": False, "error": str(error)})
        assets = {"/": ("index.html", "text/html; charset=utf-8"),
                  "/app.js": ("app.js", "text/javascript; charset=utf-8"),
                  "/style.css": ("style.css", "text/css; charset=utf-8")}
        if self.path not in assets:
            return self.send_data(404, {"error": "页面不存在。"})
        filename, content_type = assets[self.path]
        return self.send_data(200, (STATIC / filename).read_bytes(), content_type)

    def do_POST(self):
        origin = self.headers.get("Origin")
        if not self.allowed_host() or (origin and origin != f"http://{self.headers.get('Host')}"):
            return self.send_data(403, {"error": "只允许同源本机请求。"})
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= 1024 or self.headers.get("Content-Type", "").split(";")[0] != "application/json":
                raise ValueError("需要小于 1 KB 的 JSON 请求。")
            payload = json.loads(self.rfile.read(length))
            if not isinstance(payload, dict):
                raise ValueError("需要 JSON 对象。")
            if self.path == "/api/press":
                command = press_command(payload)
            elif self.path == "/api/alarm" and set(payload) == {"active"} and type(payload["active"]) is bool:
                command = f"alarm {int(payload['active'])}"
            elif self.path == "/api/release" and not payload:
                command = "release"
            else:
                return self.send_data(404, {"error": "操作不存在或参数不正确。"})
            self.send_data(200, self.server.bridge.request(command))
        except (ValueError, UnicodeError) as error:
            self.send_data(400, {"error": str(error)})
        except BridgeError as error:
            self.send_data(409, {"error": str(error)})


def create_server(port=8765, bridge_port=8766):
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    server.bridge = Bridge(bridge_port)
    return server


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--bridge-port", type=int, default=8766)
    args = parser.parse_args()
    server = create_server(args.port, args.bridge_port)
    print(f"Elevator control: http://127.0.0.1:{server.server_port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
