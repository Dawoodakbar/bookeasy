"""Serves the built app on http://localhost:8080 for local testing.

Python's plain http.server lets browsers keep old copies, so a rebuilt app
would not show up after a reload. This one tells them to always check.
"""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

WEB = Path(__file__).resolve().parent.parent / "app" / "build" / "web"


class Handler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()


ThreadingHTTPServer(("127.0.0.1", 8080), partial(Handler, directory=str(WEB))).serve_forever()
