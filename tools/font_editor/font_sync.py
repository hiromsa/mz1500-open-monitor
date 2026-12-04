"""Helpers to extract glyph metadata and sync edited 4 KB FONT.ROM data back to phase4/gen_font.py."""

from __future__ import annotations

import re
from pathlib import Path
from typing import Dict, List, Tuple

ROM_SIZE = 4096
GLYPHS_PER_PAGE = 256
BYTES_PER_GLYPH = 8

_DICT_HEADER_RE = re.compile(
    r"^(UPPER_ALPHA|LOWER_ALPHA|DIGITS_AND_SYMBOLS|GRAPH_GLYPHS|KATAKANA|HIRAGANA|EXTRA_PAGE0|EXTRA_PAGE1)\s*:\s*Dict\[int,\s*List\[str\]\]\s*=\s*\{"
)
_ENTRY_RE = re.compile(
    r'^(\s*)0x([0-9A-Fa-f]{2})\s*:\s*\[([^\]]*)\](\s*,?\s*(?:#.*)?)$'
)


def bytes_to_rows(glyph_bytes: bytes) -> List[str]:
    """Convert 8 bytes (MSB = leftmost pixel) into 8 strings of '.' and '#'."""
    if len(glyph_bytes) != BYTES_PER_GLYPH:
        raise ValueError(f"Expected 8 bytes per glyph, got {len(glyph_bytes)}")
    rows: List[str] = []
    for byte in glyph_bytes:
        rows.append("".join("#" if (byte & (0x80 >> x)) else "." for x in range(8)))
    return rows


def extract_glyph_labels(gen_font_path: Path) -> Dict[str, str]:
    """Return UI labels keyed as '{page}:{code:02X}' parsed from phase4/gen_font.py comments."""
    labels: Dict[str, str] = {}
    section = ""
    for line in gen_font_path.read_text(encoding="utf-8").splitlines():
        m_sec = _DICT_HEADER_RE.match(line)
        if m_sec:
            section = m_sec.group(1)
            continue
        if section and line.strip() == "}":
            section = ""
            continue
        if not section:
            continue
        m_ent = _ENTRY_RE.match(line)
        if not m_ent:
            continue
        code = int(m_ent.group(2), 16)
        tail = m_ent.group(4)
        comment = tail.split("#", 1)[1].strip() if "#" in tail else ""
        if not comment:
            continue
        if section == "UPPER_ALPHA":
            labels[f"0:{code:02X}"] = comment
        elif section == "LOWER_ALPHA":
            labels[f"1:{code:02X}"] = comment
        elif section == "KATAKANA":
            labels[f"0:{code:02X}"] = comment
            labels.setdefault(f"1:{code:02X}", f"{comment} (kana)")
        elif section == "HIRAGANA":
            labels[f"1:{code:02X}"] = comment
        elif section in ("DIGITS_AND_SYMBOLS", "GRAPH_GLYPHS"):
            labels[f"0:{code:02X}"] = comment
            labels[f"1:{code:02X}"] = comment

    for page in (0, 1):
        labels[f"{page}:00"] = "SPACE"
        for c in range(0xC0, 0x100):
            labels.setdefault(f"{page}:{c:02X}", f"2x2 mosaic ${c:02X}")

    return labels


def _format_entry(indent: str, code: int, rows: List[str], comment: str = "") -> str:
    formatted = ", ".join(f'"{r}"' for r in rows)
    suffix = f"  # {comment}" if comment else ""
    return f"{indent}0x{code:02X}: [{formatted}],{suffix}"


def _exec_build_font_rom(source_text: str) -> bytes:
    namespace: dict = {}
    exec(compile(source_text, "gen_font.py", "exec"), namespace)
    build_fn = namespace.get("build_font_rom")
    if build_fn is None:
        raise RuntimeError("build_font_rom() not found in gen_font.py")
    rom = bytes(build_fn())
    if len(rom) != ROM_SIZE:
        raise RuntimeError(f"build_font_rom() returned {len(rom)} bytes, expected {ROM_SIZE}")
    return rom


def _glyph_slice(rom_bytes: bytes, page: int, code: int) -> bytes:
    base = page * GLYPHS_PER_PAGE * BYTES_PER_GLYPH + code * BYTES_PER_GLYPH
    return rom_bytes[base : base + BYTES_PER_GLYPH]


def _rewrite_existing_dicts(lines: List[str], rom_bytes: bytes) -> List[str]:
    """Update glyph row literals inside existing dictionaries in gen_font.py."""
    out: List[str] = []
    section = ""
    skip_extra_block = False

    for line in lines:
        m_sec = _DICT_HEADER_RE.match(line)
        if m_sec:
            section = m_sec.group(1)
            if section in ("EXTRA_PAGE0", "EXTRA_PAGE1"):
                skip_extra_block = True
                continue
            out.append(line)
            continue

        if skip_extra_block:
            if line.strip() == "}":
                skip_extra_block = False
                section = ""
            continue

        if section and line.strip() == "}":
            section = ""
            out.append(line)
            continue

        if section:
            m_ent = _ENTRY_RE.match(line)
            if m_ent:
                indent, hex_code, _, tail = m_ent.groups()
                code = int(hex_code, 16)
                page = 1 if section in ("LOWER_ALPHA", "HIRAGANA") else 0
                rows = bytes_to_rows(_glyph_slice(rom_bytes, page, code))
                formatted = ", ".join(f'"{r}"' for r in rows)
                if not tail.lstrip().startswith(","):
                    tail = "," + tail
                out.append(f"{indent}0x{code:02X}: [{formatted}]{tail}")
                continue

        out.append(line)

    return out


def _strip_extra_loop(lines: List[str]) -> List[str]:
    """Remove any previously injected EXTRA_PAGE0/EXTRA_PAGE1 loop in build_font_rom()."""
    out: List[str] = []
    skip = False
    for line in lines:
        if line.strip() == "# Custom overrides from font editor":
            skip = True
            continue
        if skip:
            if line.strip() == "" or line.lstrip().startswith("assert len(rom)"):
                skip = False
                if line.strip():
                    out.append(line)
            continue
        out.append(line)
    # Collapse trailing extra blank lines right before def build_font_rom()
    cleaned: List[str] = []
    for line in out:
        if line.strip() == "" and len(cleaned) >= 2 and cleaned[-1].strip() == "" and cleaned[-2].strip() == "":
            continue
        cleaned.append(line)
    return cleaned


def sync_rom_to_gen_font(rom_bytes: bytes, gen_font_path: Path) -> Tuple[int, int]:
    """
    Update phase4/gen_font.py so running build_font_rom() reproduces rom_bytes identically.

    Returns (updated_extra_p0_count, updated_extra_p1_count).
    """
    if len(rom_bytes) != ROM_SIZE:
        raise ValueError(f"Expected {ROM_SIZE} bytes, got {len(rom_bytes)}")

    original_text = gen_font_path.read_text(encoding="utf-8")
    lines = _strip_extra_loop(_rewrite_existing_dicts(original_text.splitlines(), rom_bytes))
    candidate = "\n".join(lines) + ("\n" if original_text.endswith("\n") else "")

    built = _exec_build_font_rom(candidate)
    extra_p0: Dict[int, List[str]] = {}
    extra_p1: Dict[int, List[str]] = {}

    for code in range(GLYPHS_PER_PAGE):
        target0 = _glyph_slice(rom_bytes, 0, code)
        if _glyph_slice(built, 0, code) != target0:
            extra_p0[code] = bytes_to_rows(target0)
        target1 = _glyph_slice(rom_bytes, 1, code)
        if _glyph_slice(built, 1, code) != target1:
            extra_p1[code] = bytes_to_rows(target1)

    if extra_p0 or extra_p1:
        extra_block: List[str] = []
        if extra_p0:
            extra_block.append("EXTRA_PAGE0: Dict[int, List[str]] = {")
            for code in sorted(extra_p0):
                extra_block.append(_format_entry("    ", code, extra_p0[code]))
            extra_block.append("}")
            extra_block.append("")
        if extra_p1:
            extra_block.append("EXTRA_PAGE1: Dict[int, List[str]] = {")
            for code in sorted(extra_p1):
                extra_block.append(_format_entry("    ", code, extra_p1[code]))
            extra_block.append("}")
            extra_block.append("")

        final_lines: List[str] = []
        inserted_dicts = False
        for line in lines:
            if not inserted_dicts and line.startswith("def build_font_rom"):
                final_lines.extend(extra_block)
                inserted_dicts = True
            if line.lstrip().startswith("assert len(rom) == 4096"):
                final_lines.append("    # Custom overrides from font editor")
                if extra_p0:
                    final_lines.append("    for code, rows in EXTRA_PAGE0.items():")
                    final_lines.append("        put(0, code, rows)")
                if extra_p1:
                    final_lines.append("    for code, rows in EXTRA_PAGE1.items():")
                    final_lines.append("        put(1, code, rows)")
                final_lines.append("")
            final_lines.append(line)
        candidate = "\n".join(final_lines) + ("\n" if original_text.endswith("\n") else "")

    verified = _exec_build_font_rom(candidate)
    if verified != rom_bytes:
        raise RuntimeError("gen_font.py verification mismatch after sync")

    newline = "\r\n" if "\r\n" in original_text else "\n"
    with gen_font_path.open("w", encoding="utf-8", newline=newline) as fh:
        fh.write(candidate)
    return len(extra_p0), len(extra_p1)
