#!/usr/bin/env python3
"""Local JSON API with SMART health for Glance (loopback only)."""

import json
import subprocess
import threading
import time
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HOST = "127.0.0.1"
PORT = 8092
DEVICES = ["/dev/sda", "/dev/sdb"]
CACHE_SECONDS = 30
_lock = threading.Lock()
_cache = {"at": 0.0, "payload": None}


def run_smartctl(device):
    try:
        proc = subprocess.run(
            ["smartctl", "--json=c", "-a", device],
            capture_output=True,
            text=True,
            timeout=20,
        )
    except Exception as exc:  # noqa: BLE001
        return None, str(exc)
    raw = proc.stdout.strip()
    if not raw:
        err = proc.stderr.strip() or f"smartctl exit {proc.returncode}"
        return None, err
    try:
        return json.loads(raw), None
    except json.JSONDecodeError as exc:
        return None, f"json invalido: {exc}"


def attr_value(table, attr_id):
    for item in table or []:
        if item.get("id") == attr_id:
            raw = item.get("raw") or {}
            value = raw.get("value")
            return value if value is not None else raw.get("string")
    return None


def fmt(value):
    return "n/a" if value is None else str(value)


def collect_disk(device):
    data, err = run_smartctl(device)
    if data is None:
        return {
            "device": device,
            "model": "?",
            "serial": "",
            "capacity_gb": "",
            "status": "ERRO",
            "alert": True,
            "temperature_c": "n/a",
            "power_on_hours": "n/a",
            "power_cycles": "n/a",
            "reallocated": "n/a",
            "pending": "n/a",
            "uncorrectable": "n/a",
            "error": err or "falha ao consultar smartctl",
        }

    attrs = (data.get("ata_smart_attributes") or {}).get("table") or []
    nvme = data.get("nvme_smart_health_information_log") or {}

    passed = (data.get("smart_status") or {}).get("passed")
    if passed is True:
        status = "PASSED"
    elif passed is False:
        status = "FAILED"
    else:
        status = "N/A"

    temp = (data.get("temperature") or {}).get("current")
    if temp is None:
        temp = nvme.get("temperature")

    hours = (data.get("power_on_time") or {}).get("hours")
    if hours is None:
        hours = nvme.get("power_on_hours")

    cycles = data.get("power_cycle_count")
    if cycles is None:
        cycles = nvme.get("power_cycles")

    reallocated = attr_value(attrs, 5)
    pending = attr_value(attrs, 197)
    uncorrectable = attr_value(attrs, 198)
    media_errors = nvme.get("media_errors")
    if media_errors is not None and uncorrectable is None:
        uncorrectable = media_errors

    capacity_bytes = (data.get("user_capacity") or {}).get("bytes")
    capacity_gb = round(capacity_bytes / (1024 ** 3)) if capacity_bytes else None

    def num(v):
        return v if isinstance(v, (int, float)) else None

    alert = any((
        passed is False,
        (num(reallocated) or 0) > 0,
        (num(pending) or 0) > 0,
        (num(uncorrectable) or 0) > 0,
    ))

    return {
        "device": device,
        "model": str(data.get("model_name") or data.get("product") or "?").strip(),
        "serial": data.get("serial_number") or "",
        "capacity_gb": fmt(capacity_gb),
        "status": status,
        "alert": alert,
        "temperature_c": fmt(temp),
        "power_on_hours": fmt(hours),
        "power_cycles": fmt(cycles),
        "reallocated": fmt(reallocated),
        "pending": fmt(pending),
        "uncorrectable": fmt(uncorrectable),
        "error": "",
    }


def get_payload():
    with _lock:
        now = time.time()
        if _cache["payload"] is not None and now - _cache["at"] < CACHE_SECONDS:
            return _cache["payload"]
        disks = [collect_disk(dev) for dev in DEVICES]
        payload = {
            "updated": datetime.now(timezone.utc).isoformat(),
            "disks": disks,
        }
        _cache["payload"] = payload
        _cache["at"] = now
        return payload


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802
        if self.path.split("?")[0] in ("/health", "/healthz"):
            body = b'{"status":"ok"}'
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.split("?")[0] not in ("/", "/disks"):
            self.send_response(404)
            self.end_headers()
            return
        try:
            payload = get_payload()
        except Exception as exc:  # noqa: BLE001
            body = json.dumps({"error": str(exc)}).encode("utf-8")
            self.send_response(500)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt_str, *args):
        pass


if __name__ == "__main__":
    ThreadingHTTPServer.allow_reuse_address = True
    server = ThreadingHTTPServer((HOST, PORT), Handler)
    server.serve_forever()
