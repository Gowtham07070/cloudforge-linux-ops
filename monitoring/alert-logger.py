#!/usr/bin/env python3
"""Tiny Alertmanager webhook receiver that prints alerts to the terminal.

Run it next to the monitoring stack to watch alerts fire and resolve during a failure drill:
    python3 monitoring/alert-logger.py            # listens on 127.0.0.1:5001
    PORT=5055 python3 monitoring/alert-logger.py  # custom port
"""
import json
import os
import sys
from datetime import datetime
from http.server import BaseHTTPRequestHandler, HTTPServer


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        try:
            payload = json.loads(self.rfile.read(length) or b"{}")
        except json.JSONDecodeError:
            self.send_response(400)
            self.end_headers()
            return
        for alert in payload.get("alerts", []):
            labels = alert.get("labels", {})
            summary = alert.get("annotations", {}).get("summary", "")
            print(
                f"{datetime.now():%H:%M:%S} [{alert.get('status', '?').upper()}] "
                f"{labels.get('alertname', '?')} severity={labels.get('severity', '?')} {summary}",
                flush=True,
            )
        self.send_response(200)
        self.end_headers()

    def log_message(self, *_args):  # keep stdout for alerts only
        pass


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "5001"))
    print(f"alert-logger listening on 127.0.0.1:{port}", flush=True)
    try:
        HTTPServer(("127.0.0.1", port), Handler).serve_forever()
    except KeyboardInterrupt:
        sys.exit(0)
