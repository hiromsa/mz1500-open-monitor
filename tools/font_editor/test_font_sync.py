#!/usr/bin/env python3
"""Tests for tools/font_editor/font_sync.py and server.py."""

from __future__ import annotations

import base64
import json
import shutil
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path

EDITOR_DIR = Path(__file__).resolve().parent
REPO_ROOT = EDITOR_DIR.parent.parent
SRC_DIR = REPO_ROOT / "src"
ROMS_DIR = REPO_ROOT / "roms"

sys.path.insert(0, str(EDITOR_DIR))
import font_sync  # noqa: E402
import server  # noqa: E402


class FontSyncTests(unittest.TestCase):
    def test_extract_glyph_labels_contains_expected_entries(self) -> None:
        labels = font_sync.extract_glyph_labels(SRC_DIR / "gen_font.py")
        self.assertEqual(labels["0:00"], "SPACE")
        self.assertEqual(labels["0:01"], "A")
        self.assertEqual(labels["1:01"], "a")
        self.assertEqual(labels["0:20"], "0")
        self.assertEqual(labels["1:20"], "0")
        self.assertIn("2x2 mosaic", labels["0:FF"])

    def test_sync_round_trip_and_extra_cleanup(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_gen = Path(tmp) / "gen_font.py"
            shutil.copy2(SRC_DIR / "gen_font.py", tmp_gen)
            orig_rom = (ROMS_DIR / "FONT.ROM").read_bytes()

            # 1) Unchanged ROM -> reproduces exact bytes deterministically
            base_e0, base_e1 = font_sync.sync_rom_to_gen_font(orig_rom, tmp_gen)
            self.assertEqual(font_sync._exec_build_font_rom(tmp_gen.read_text(encoding="utf-8")), orig_rom)

            # 2) Edit Page 0 ('A'), Page 1 ('a'), and an arbitrary mosaic/unassigned slot ($FF)
            edited = bytearray(orig_rom)
            edited[0x01 * 8 : 0x01 * 8 + 8] = bytes([b ^ 0xFF for b in edited[0x01 * 8 : 0x01 * 8 + 8]])
            edited[2048 + 0x01 * 8 : 2048 + 0x01 * 8 + 8] = bytes([b ^ 0xFF for b in edited[2048 + 0x01 * 8 : 2048 + 0x01 * 8 + 8]])
            edited[0xFF * 8 : 0xFF * 8 + 8] = bytes([b ^ 0x55 for b in edited[0xFF * 8 : 0xFF * 8 + 8]])
            edited[2048 + 0xFF * 8 : 2048 + 0xFF * 8 + 8] = bytes([b ^ 0xAA for b in edited[2048 + 0xFF * 8 : 2048 + 0xFF * 8 + 8]])
            edited_bytes = bytes(edited)

            e0, e1 = font_sync.sync_rom_to_gen_font(edited_bytes, tmp_gen)
            self.assertGreaterEqual(e0, 1)
            self.assertGreaterEqual(e1, 1)
            self.assertEqual(font_sync._exec_build_font_rom(tmp_gen.read_text(encoding="utf-8")), edited_bytes)

            # 3) Sync back to original ROM -> round-trips cleanly to baseline counts and bytes
            r0, r1 = font_sync.sync_rom_to_gen_font(orig_rom, tmp_gen)
            self.assertEqual((r0, r1), (base_e0, base_e1))
            text_after = tmp_gen.read_text(encoding="utf-8")
            self.assertEqual(font_sync._exec_build_font_rom(text_after), orig_rom)


class ServerApiTests(unittest.TestCase):
    def test_get_state_and_save_rom(self) -> None:
        httpd = server.ThreadingHTTPServer(("127.0.0.1", 0), server.FontEditorHandler)
        port = httpd.server_address[1]
        thread = threading.Thread(target=httpd.serve_forever, daemon=True)
        thread.start()
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{port}/") as resp:
                self.assertEqual(resp.status, 200)
                html = resp.read().decode("utf-8")
                self.assertIn("MZ-1500", html)

            with urllib.request.urlopen(f"http://127.0.0.1:{port}/api/state") as resp:
                self.assertEqual(resp.status, 200)
                payload = json.loads(resp.read().decode("utf-8"))
                rom_bytes = base64.b64decode(payload["romBase64"])
                self.assertEqual(len(rom_bytes), 4096)
                self.assertEqual(payload["labels"]["0:01"], "A")

            with tempfile.TemporaryDirectory() as tmp:
                out_rom = Path(tmp) / "test_out.rom"
                req = urllib.request.Request(
                    f"http://127.0.0.1:{port}/api/save-rom",
                    data=json.dumps({"path": str(out_rom), "romBase64": payload["romBase64"]}).encode("utf-8"),
                    headers={"Content-Type": "application/json"},
                    method="POST",
                )
                with urllib.request.urlopen(req) as resp:
                    self.assertEqual(resp.status, 200)
                    res_json = json.loads(resp.read().decode("utf-8"))
                    self.assertTrue(res_json["ok"])
                self.assertEqual(out_rom.read_bytes(), rom_bytes)

            bad_req = urllib.request.Request(
                f"http://127.0.0.1:{port}/api/save-rom",
                data=json.dumps({"romBase64": base64.b64encode(b"123").decode("ascii")}).encode("utf-8"),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            with self.assertRaises(urllib.error.HTTPError) as ctx:
                urllib.request.urlopen(bad_req)
            self.assertEqual(ctx.exception.code, 400)
        finally:
            httpd.shutdown()
            httpd.server_close()


if __name__ == "__main__":
    unittest.main(verbosity=2)
