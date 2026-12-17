#!/usr/bin/env python3
"""Lokaler Empfänger für die Aufnahmen aus index.html?record=N&post=1.

Lauscht nur auf 127.0.0.1:8772 und schreibt jede per POST gesendete Datei in diesen Ordner (export/).
Der Dateiname kommt aus dem Pfad (/ClaudeTouch-Launch-48s.mp4); erlaubt sind nur Buchstaben, Ziffern, Punkt,
Bindestrich und Unterstrich, Endung .mp4 oder .webm. Beenden mit Ctrl+C.
"""
import os
import re
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import unquote

OUT = os.path.dirname(os.path.abspath(__file__))
NAME = re.compile(r"^[A-Za-z0-9._-]+\.(mp4|webm)$")
MAX = 1 << 30  # 1 GiB


class Handler(BaseHTTPRequestHandler):
    def cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.send_header("Access-Control-Allow-Private-Network", "true")

    def do_OPTIONS(self):
        self.send_response(204)
        self.cors()
        self.end_headers()

    def do_POST(self):
        name = unquote(self.path.lstrip("/"))
        n = int(self.headers.get("Content-Length", "0") or 0)
        if not NAME.match(name) or n <= 0 or n > MAX:
            self.send_response(400)
            self.cors()
            self.end_headers()
            return
        data = b""
        while len(data) < n:
            chunk = self.rfile.read(min(1 << 20, n - len(data)))
            if not chunk:
                break
            data += chunk
        path = os.path.join(OUT, name)
        tmp = path + ".part"
        with open(tmp, "wb") as f:
            f.write(data)
        os.replace(tmp, path)
        print(f"gespeichert: {path} ({len(data)} Bytes)", flush=True)
        self.send_response(200)
        self.cors()
        self.send_header("Content-Type", "text/plain")
        self.end_headers()
        self.wfile.write(f"ok {len(data)}".encode())


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8772
    print(f"Empfänger auf http://127.0.0.1:{port}, schreibt nach {OUT}", flush=True)
    HTTPServer(("127.0.0.1", port), Handler).serve_forever()
