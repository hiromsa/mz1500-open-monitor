#!/usr/bin/env python3
"""
Local Web Font Editor server for MZ-1500 Open Monitor (4 KB FONT.ROM).
Uses only Python standard library modules; opens in the user's browser.
"""

from __future__ import annotations

import argparse
import base64
import json
import mimetypes
import sys
import threading
import webbrowser
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Optional

EDITOR_DIR = Path(__file__).resolve().parent
REPO_ROOT = EDITOR_DIR.parent.parent
PHASE4_DIR = REPO_ROOT / "phase4"
DEFAULT_ROM_PATH = PHASE4_DIR / "FONT.ROM"
GEN_FONT_PATH = PHASE4_DIR / "gen_font.py"

sys.path.insert(0, str(EDITOR_DIR))
import font_sync  # noqa: E402

ROM_SIZE = font_sync.ROM_SIZE


def _resolve_target_rom(rel_or_abs: Optional[str]) -> Path:
    if not rel_or_abs:
        return DEFAULT_ROM_PATH
    p = Path(rel_or_abs)
    if not p.is_absolute():
        p = (REPO_ROOT / p).resolve()
    return p


class FontEditorHandler(BaseHTTPRequestHandler):
    server_version = "Mz1500FontEditor/1.0"

    def log_message(self, format: str, *args) -> None:  # noqa: A002
        return  # Keep console clean

    def _send_json(self, status: int, payload: dict) -> None:
        raw = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(raw)

    def _read_json_body(self) -> dict:
        length = int(self.headers.get("Content-Length", "0"))
        if length <= 0 or length > 256 * 1024:
            raise ValueError("Invalid request body size")
        return json.loads(self.rfile.read(length).decode("utf-8"))

    def do_GET(self) -> None:  # noqa: N802
        path_only = self.path.split("?", 1)[0]

        if path_only == "/api/state":
            rom_bytes = DEFAULT_ROM_PATH.read_bytes() if DEFAULT_ROM_PATH.exists() else bytes(ROM_SIZE)
            if len(rom_bytes) != ROM_SIZE:
                self._send_json(HTTPStatus.INTERNAL_SERVER_ERROR, {"error": f"Invalid ROM size: {len(rom_bytes)}"})
                return
            labels = font_sync.extract_glyph_labels(GEN_FONT_PATH) if GEN_FONT_PATH.exists() else {}
            self._send_json(
                HTTPStatus.OK,
                {
                    "romPath": str(DEFAULT_ROM_PATH.relative_to(REPO_ROOT)).replace("\\", "/"),
                    "genFontPath": str(GEN_FONT_PATH.relative_to(REPO_ROOT)).replace("\\", "/"),
                    "romBase64": base64.b64encode(rom_bytes).decode("ascii"),
                    "labels": labels,
                },
            )
            return

        rel = "index.html" if path_only == "/" else path_only.lstrip("/")
        if ".." in rel or "/" in rel or "\\" in rel:
            self.send_error(HTTPStatus.FORBIDDEN)
            return

        target = EDITOR_DIR / rel
        if not target.is_file():
            self.send_error(HTTPStatus.NOT_FOUND)
            return

        ctype, _ = mimetypes.guess_type(target.name)
        data = target.read_bytes()
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", f"{ctype or 'application/octet-stream'}; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self) -> None:  # noqa: N802
        path_only = self.path.split("?", 1)[0]
        try:
            body = self._read_json_body()
        except Exception as exc:
            self._send_json(HTTPStatus.BAD_REQUEST, {"error": str(exc)})
            return

        b64 = body.get("romBase64")
        if not isinstance(b64, str):
            self._send_json(HTTPStatus.BAD_REQUEST, {"error": "Missing romBase64"})
            return

        try:
            rom_bytes = base64.b64decode(b64, validate=True)
        except Exception as exc:
            self._send_json(HTTPStatus.BAD_REQUEST, {"error": f"Invalid base64: {exc}"})
            return

        if len(rom_bytes) != ROM_SIZE:
            self._send_json(HTTPStatus.BAD_REQUEST, {"error": f"ROM must be {ROM_SIZE} bytes (got {len(rom_bytes)})"})
            return

        if path_only == "/api/save-rom":
            target = _resolve_target_rom(body.get("path"))
            target.write_bytes(rom_bytes)
            self._send_json(HTTPStatus.OK, {"ok": True, "path": str(target), "bytes": len(rom_bytes)})
            return

        if path_only == "/api/sync-gen-font":
            if not GEN_FONT_PATH.exists():
                self._send_json(HTTPStatus.NOT_FOUND, {"error": "phase4/gen_font.py not found"})
                return
            try:
                p0_extra, p1_extra = font_sync.sync_rom_to_gen_font(rom_bytes, GEN_FONT_PATH)
                DEFAULT_ROM_PATH.write_bytes(rom_bytes)
                self._send_json(
                    HTTPStatus.OK,
                    {
                        "ok": True,
                        "extraPage0": p0_extra,
                        "extraPage1": p1_extra,
                        "path": str(GEN_FONT_PATH),
                    },
                )
            except Exception as exc:
                self._send_json(HTTPStatus.INTERNAL_SERVER_ERROR, {"error": str(exc)})
            return

        self.send_error(HTTPStatus.NOT_FOUND)


def main() -> None:
    parser = argparse.ArgumentParser(description="MZ-1500 Open Monitor Font Editor")
    parser.add_argument("--port", type=int, default=0, help="Port to bind (default: ephemeral free port)")
    parser.add_argument("--no-browser", action="store_true", help="Do not open web browser automatically")
    args = parser.parse_args()

    server = ThreadingHTTPServer(("127.0.0.1", args.port), FontEditorHandler)
    port = server.server_address[1]
    url = f"http://127.0.0.1:{port}/"
    print(f"MZ-1500 Font Editor running at {url}")
    print(f"Editing ROM: {DEFAULT_ROM_PATH}")
    print("Press Ctrl+C to stop.")

    if not args.no_browser:
        threading.Timer(0.3, lambda: webbrowser.open(url)).start()

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nStopped.")
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
