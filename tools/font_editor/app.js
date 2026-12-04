(() => {
  "use strict";

  const ROM_SIZE = 4096;
  const GLYPHS_PER_PAGE = 256;
  const BYTES_PER_GLYPH = 8;
  const REF_STORAGE_KEY = "mz1500_font_editor_ref_b64";
  const REF_NAME_STORAGE_KEY = "mz1500_font_editor_ref_name";
  const PREFS_STORAGE_KEY = "mz1500_font_editor_prefs";

  // MZ-1500 display-code table matching src/monitor_ipl.asm ADCN_TBL & src/gen_font.py
  const UNICODE_TO_MZ = (() => {
    const m = new Map();
    m.set(" ", [0, 0x00]);
    for (let i = 0; i < 26; i++) {
      m.set(String.fromCharCode(65 + i), [0, 0x01 + i]);
      m.set(String.fromCharCode(97 + i), [1, 0x01 + i]);
    }
    for (let i = 0; i < 10; i++) {
      m.set(String.fromCharCode(48 + i), [0, 0x20 + i]);
    }
    const sym = {
      "-": 0x2a, "=": 0x2b, ";": 0x2c, "/": 0x2d, ".": 0x2e, ",": 0x2f,
      "_": 0x45, "?": 0x49, ":": 0x4f, "^": 0x50, "<": 0x51, "[": 0x52,
      "]": 0x54, "@": 0x55, ">": 0x57, "\\": 0x59, "¥": 0x59, "!": 0x61,
      "\"": 0x62, "#": 0x63, "$": 0x64, "%": 0x65, "&": 0x66, "'": 0x67,
      "(": 0x68, ")": 0x69, "+": 0x6a, "*": 0x6b, "π": 0x1b,
      "┌": 0x30, "┐": 0x31, "└": 0x32, "┘": 0x33, "│": 0x34, "─": 0x35,
      "┬": 0x37, "┴": 0x38, "├": 0x39, "┤": 0x3a, "┼": 0x3b, "█": 0x43,
    };
    for (const [ch, code] of Object.entries(sym)) m.set(ch, [0, code]);

    const kanaPairs = [
      ["ア", "ｱ", "あ", 0xa3], ["イ", "ｲ", "い", 0x85], ["ウ", "ｳ", "う", 0xa4],
      ["エ", "ｴ", "え", 0xa5], ["オ", "ｵ", "お", 0xa6],
      ["カ", "ｶ", "か", 0x94], ["キ", "ｷ", "き", 0x87], ["ク", "ｸ", "く", 0x88],
      ["ケ", "ｹ", "け", 0x9c], ["コ", "ｺ", "こ", 0x82],
      ["サ", "ｻ", "さ", 0x98], ["シ", "ｼ", "し", 0x84], ["ス", "ｽ", "す", 0x92],
      ["セ", "ｾ", "せ", 0x90], ["ソ", "ｿ", "そ", 0x83],
      ["タ", "ﾀ", "た", 0x91], ["チ", "ﾁ", "ち", 0x81], ["ツ", "ﾂ", "つ", 0x9a],
      ["テ", "ﾃ", "て", 0x97], ["ト", "ﾄ", "と", 0x93],
      ["ナ", "ﾅ", "な", 0x95], ["ニ", "ﾆ", "に", 0x89], ["ヌ", "ﾇ", "ぬ", 0xa1],
      ["ネ", "ﾈ", "ね", 0xaf], ["ノ", "ﾉ", "の", 0x8b],
      ["ハ", "ﾊ", "は", 0x86], ["ヒ", "ﾋ", "ひ", 0x96], ["フ", "ﾌ", "ふ", 0xa2],
      ["ヘ", "ﾍ", "へ", 0xab], ["ホ", "ﾎ", "ほ", 0xaa],
      ["マ", "ﾏ", "ま", 0x8a], ["ミ", "ﾐ", "み", 0x8e], ["ム", "ﾑ", "む", 0xb0],
      ["メ", "ﾒ", "め", 0xad], ["モ", "ﾓ", "も", 0x8d],
      ["ヤ", "ﾔ", "や", 0xa7], ["ユ", "ﾕ", "ゆ", 0xa8], ["ヨ", "ﾖ", "よ", 0xa9],
      ["ラ", "ﾗ", "ら", 0x8f], ["リ", "ﾘ", "り", 0x8c], ["ル", "ﾙ", "る", 0xae],
      ["レ", "ﾚ", "れ", 0xac], ["ロ", "ﾛ", "ろ", 0x9b],
      ["ワ", "ﾜ", "わ", 0xa0], ["ン", "ﾝ", "ん", 0x99], ["ヲ", "ｦ", "を", 0xb3],
      ["。", "｡", null, 0xbd], ["ー", "ｰ", null, 0xbf], ["゛", "ﾞ", null, 0xbc],
      ["゜", "ﾟ", null, 0xb8], ["、", "､", null, 0x9d], ["「", "｢", null, 0x9e],
      ["」", "｣", null, 0x9f], ["・", "･", null, 0xb1],
      ["ァ", "ｧ", "ぁ", 0xb4], ["ィ", "ｨ", "ぃ", 0xb5], ["ゥ", "ｩ", "ぅ", 0xb6],
      ["ェ", "ｪ", "ぇ", 0xb7], ["ォ", "ｫ", "ぉ", 0xb9],
      ["ャ", "ｬ", "ゃ", 0xba], ["ュ", "ｭ", "ゅ", 0xbb], ["ョ", "ｮ", "ょ", 0xbe],
      ["ッ", "ｯ", "っ", 0xb2],
    ];
    for (const [fullK, halfK, hira, code] of kanaPairs) {
      m.set(fullK, [0, code]);
      m.set(halfK, [0, code]);
      if (hira) m.set(hira, [1, code]);
    }
    return m;
  })();

  const state = {
    selfRom: new Uint8Array(ROM_SIZE),
    baselineRom: new Uint8Array(ROM_SIZE),
    refRom: null,
    refName: "",
    selfPath: "roms/FONT.ROM",
    labels: {},
    pageView: "0", // "0" | "1" | "all"
    selectedPage: 0,
    selectedCode: 0x01,
    overviewZoom: 3,
    showDiffOverview: true,
    tool: "pen", // "pen" | "select"
    selection: null, // {x, y, w, h}
    floatingPaste: null, // {x, y, w, h, pixels: Uint8Array, fromSelection: bool}
    clipboardRect: null, // {w, h, pixels: Uint8Array}
    clipboardGlyph: null, // Uint8Array(8)
    transparentPaste: false,
    wrapShift: false,
    linkShared: true,
    linkGraphics: true,
    showGrid: true,
    showCenterGuide: true,
    showGhost: false,
    showDiffPixel: true,
    undoStack: [],
    redoStack: [],
    dirty: false,
    hoverCell: null, // {x, y}
    dragState: null,
    contextTarget: null,
    hasServer: false,
    previewColor: "white",
    previewScale: 2,
  };

  // DOM helpers
  const $ = (id) => document.getElementById(id);

  function bytesToBase64(bytes) {
    let bin = "";
    for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
    return btoa(bin);
  }

  function base64ToBytes(b64) {
    const bin = atob(b64);
    const arr = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
    return arr;
  }

  function glyphOffset(page, code) {
    return (page * GLYPHS_PER_PAGE + code) * BYTES_PER_GLYPH;
  }

  function getGlyphBytes(rom, page, code) {
    const off = glyphOffset(page, code);
    return rom.slice(off, off + BYTES_PER_GLYPH);
  }

  function getPixel(rom, page, code, x, y) {
    if (x < 0 || x >= 8 || y < 0 || y >= 8) return 0;
    const b = rom[glyphOffset(page, code) + y];
    return (b >> (7 - x)) & 1;
  }

  function setPixelInBytes(bytes8, x, y, val) {
    if (x < 0 || x >= 8 || y < 0 || y >= 8) return;
    const mask = 1 << (7 - x);
    if (val) bytes8[y] |= mask;
    else bytes8[y] &= ~mask;
  }

  function glyphsEqual(romA, romB, page, code) {
    const off = glyphOffset(page, code);
    for (let i = 0; i < 8; i++) {
      if (romA[off + i] !== romB[off + i]) return false;
    }
    return true;
  }

  function getGlyphLabel(page, code) {
    const key = `${page}:${code.toString(16).toUpperCase().padStart(2, "0")}`;
    return state.labels[key] || "";
  }

  function setStatus(msg) {
    $("statusMessage").textContent = msg;
  }

  function isSharedCodeRange(code) {
    if (code === 0x00 || (code >= 0x1b && code <= 0x7f)) return true;
    if (state.linkGraphics && code >= 0xc0 && code <= 0xff) return true;
    return false;
  }

  function isLinkedSharedCode(code) {
    return state.linkShared && isSharedCodeRange(code);
  }

  function updateDirtyFlag() {
    let changed = false;
    for (let i = 0; i < ROM_SIZE; i++) {
      if (state.selfRom[i] !== state.baselineRom[i]) {
        changed = true;
        break;
      }
    }
    state.dirty = changed;
    $("dirtyBadge").classList.toggle("hidden", !changed);
  }

  // Undo / Redo (supports single glyph or linked P0/P1 batch snapshots)
  function pushUndoBatch(changes, desc) {
    const filtered = [];
    for (const ch of changes) {
      let same = true;
      for (let i = 0; i < 8; i++) {
        if (ch.before[i] !== ch.after[i]) {
          same = false;
          break;
        }
      }
      if (!same) {
        filtered.push({
          page: ch.page,
          code: ch.code,
          before: new Uint8Array(ch.before),
          after: new Uint8Array(ch.after),
        });
      }
    }
    if (filtered.length === 0) return;
    state.undoStack.push({ changes: filtered, desc });
    if (state.undoStack.length > 300) state.undoStack.shift();
    state.redoStack.length = 0;
    updateUndoButtons();
  }

  function pushUndo(page, code, prevBytes8, nextBytes8, desc) {
    pushUndoBatch([{ page, code, before: prevBytes8, after: nextBytes8 }], desc);
  }

  function applyUndoBatch(changes, useAfter) {
    for (const ch of changes) {
      const src = useAfter ? ch.after : ch.before;
      const off = glyphOffset(ch.page, ch.code);
      for (let i = 0; i < 8; i++) state.selfRom[off + i] = src[i];
    }
    if (changes.length > 0 && changes.length <= 2) {
      state.selectedPage = changes[0].page;
      state.selectedCode = changes[0].code;
      syncPageUiIfNeeded();
    }
    updateDirtyFlag();
    renderAll();
  }

  function undo() {
    commitFloatingIfActive();
    const entry = state.undoStack.pop();
    if (!entry) return;
    state.redoStack.push(entry);
    applyUndoBatch(entry.changes, false);
    updateUndoButtons();
    setStatus(`元に戻しました: ${entry.desc || ""}`);
  }

  function redo() {
    commitFloatingIfActive();
    const entry = state.redoStack.pop();
    if (!entry) return;
    state.undoStack.push(entry);
    applyUndoBatch(entry.changes, true);
    updateUndoButtons();
    setStatus(`やり直しました: ${entry.desc || ""}`);
  }

  function updateUndoButtons() {
    $("undoBtn").disabled = state.undoStack.length === 0;
    $("redoBtn").disabled = state.redoStack.length === 0;
  }

  function mutateCurrentGlyph(desc, fn) {
    const p = state.selectedPage;
    const c = state.selectedCode;
    const before = getGlyphBytes(state.selfRom, p, c);
    const next = new Uint8Array(before);
    fn(next);
    const linked = isLinkedSharedCode(c);
    const otherPage = p ^ 1;
    const otherBefore = linked ? getGlyphBytes(state.selfRom, otherPage, c) : null;

    const off = glyphOffset(p, c);
    for (let i = 0; i < 8; i++) state.selfRom[off + i] = next[i];
    const changes = [{ page: p, code: c, before, after: next }];
    if (linked) {
      const otherOff = glyphOffset(otherPage, c);
      for (let i = 0; i < 8; i++) state.selfRom[otherOff + i] = next[i];
      changes.push({ page: otherPage, code: c, before: otherBefore, after: next });
    }
    pushUndoBatch(changes, desc);
    updateDirtyFlag();
    renderAll();
  }

  function syncSharedPage0ToPage1() {
    commitFloatingIfActive();
    const changes = [];
    for (let c = 0; c < GLYPHS_PER_PAGE; c++) {
      if (!isSharedCodeRange(c)) continue;
      const src = getGlyphBytes(state.selfRom, 0, c);
      const dstBefore = getGlyphBytes(state.selfRom, 1, c);
      let same = true;
      for (let i = 0; i < 8; i++) {
        if (src[i] !== dstBefore[i]) { same = false; break; }
      }
      if (same) continue;
      const off1 = glyphOffset(1, c);
      for (let i = 0; i < 8; i++) state.selfRom[off1 + i] = src[i];
      changes.push({ page: 1, code: c, before: dstBefore, after: src });
    }
    if (changes.length === 0) {
      setStatus("Page 0 と Page 1 の共通範囲はすでに一致しています");
      return;
    }
    pushUndoBatch(changes, `P0→P1 共通同期 (${changes.length}文字)`);
    updateDirtyFlag();
    renderAll();
    setStatus(`Page 0 → Page 1 共通範囲を同期しました (${changes.length}文字)`);
  }

  // Selection & Floating Paste helpers
  function normalizeRect(x0, y0, x1, y1) {
    const minX = Math.max(0, Math.min(7, Math.min(x0, x1)));
    const maxX = Math.max(0, Math.min(7, Math.max(x0, x1)));
    const minY = Math.max(0, Math.min(7, Math.min(y0, y1)));
    const maxY = Math.max(0, Math.min(7, Math.max(y0, y1)));
    return { x: minX, y: minY, w: maxX - minX + 1, h: maxY - minY + 1 };
  }

  function pointInRect(x, y, rect) {
    return rect && x >= rect.x && x < rect.x + rect.w && y >= rect.y && y < rect.y + rect.h;
  }

  function extractRectFromGlyph(bytes8, rect) {
    const pixels = new Uint8Array(rect.w * rect.h);
    for (let dy = 0; dy < rect.h; dy++) {
      for (let dx = 0; dx < rect.w; dx++) {
        pixels[dy * rect.w + dx] = (bytes8[rect.y + dy] >> (7 - (rect.x + dx))) & 1;
      }
    }
    return { w: rect.w, h: rect.h, pixels };
  }

  function commitFloatingIfActive() {
    if (!state.floatingPaste) return;
    const fp = state.floatingPaste;
    const p = fp.page;
    const c = fp.code;
    const before = fp.baseBefore || getGlyphBytes(state.selfRom, p, c);
    const next = new Uint8Array(getGlyphBytes(state.selfRom, p, c));
    for (let dy = 0; dy < fp.h; dy++) {
      for (let dx = 0; dx < fp.w; dx++) {
        const tx = fp.x + dx;
        const ty = fp.y + dy;
        if (tx < 0 || tx >= 8 || ty < 0 || ty >= 8) continue;
        const v = fp.pixels[dy * fp.w + dx];
        if (state.transparentPaste && v === 0) continue;
        setPixelInBytes(next, tx, ty, v);
      }
    }
    const off = glyphOffset(p, c);
    for (let i = 0; i < 8; i++) state.selfRom[off + i] = next[i];
    const changes = [{ page: p, code: c, before, after: next }];
    if (isLinkedSharedCode(c)) {
      const otherPage = p ^ 1;
      const otherBefore = getGlyphBytes(state.selfRom, otherPage, c);
      const otherOff = glyphOffset(otherPage, c);
      for (let i = 0; i < 8; i++) state.selfRom[otherOff + i] = next[i];
      changes.push({ page: otherPage, code: c, before: otherBefore, after: next });
    }
    pushUndoBatch(changes, "範囲貼付/移動");
    state.floatingPaste = null;
    updateDirtyFlag();
    renderAll();
  }

  function cancelFloatingOrSelection() {
    if (state.floatingPaste) {
      const fp = state.floatingPaste;
      if (fp.baseBefore) {
        const off = glyphOffset(fp.page, fp.code);
        for (let i = 0; i < 8; i++) state.selfRom[off + i] = fp.baseBefore[i];
      }
      state.floatingPaste = null;
      state.selection = null;
      renderAll();
      setStatus("移動/貼付をキャンセルしました");
      return true;
    }
    if (state.selection) {
      state.selection = null;
      renderEditorArea();
      setStatus("選択を解除しました");
      return true;
    }
    return false;
  }

  function liftSelectionToFloating() {
    if (!state.selection || state.floatingPaste) return false;
    const rect = state.selection;
    const p = state.selectedPage;
    const c = state.selectedCode;
    const baseBefore = getGlyphBytes(state.selfRom, p, c);
    const extracted = extractRectFromGlyph(baseBefore, rect);
    const cleared = new Uint8Array(baseBefore);
    for (let dy = 0; dy < rect.h; dy++) {
      for (let dx = 0; dx < rect.w; dx++) {
        setPixelInBytes(cleared, rect.x + dx, rect.y + dy, 0);
      }
    }
    const off = glyphOffset(p, c);
    for (let i = 0; i < 8; i++) state.selfRom[off + i] = cleared[i];
    state.floatingPaste = {
      page: p,
      code: c,
      x: rect.x,
      y: rect.y,
      w: rect.w,
      h: rect.h,
      pixels: extracted.pixels,
      baseBefore,
    };
    return true;
  }

  function copySelectionOrGlyph() {
    if (state.floatingPaste) {
      state.clipboardRect = {
        w: state.floatingPaste.w,
        h: state.floatingPaste.h,
        pixels: new Uint8Array(state.floatingPaste.pixels),
      };
      setStatus(`選択範囲 (${state.clipboardRect.w}x${state.clipboardRect.h}) をコピーしました`);
      return;
    }
    const rect = state.selection || { x: 0, y: 0, w: 8, h: 8 };
    const bytes8 = getGlyphBytes(state.selfRom, state.selectedPage, state.selectedCode);
    state.clipboardRect = extractRectFromGlyph(bytes8, rect);
    setStatus(`範囲 (${rect.w}x${rect.h}) をコピーしました`);
  }

  function cutSelectionOrGlyph() {
    if (state.floatingPaste) {
      copySelectionOrGlyph();
      const fp = state.floatingPaste;
      const before = fp.baseBefore;
      const after = getGlyphBytes(state.selfRom, fp.page, fp.code);
      const changes = [{ page: fp.page, code: fp.code, before, after }];
      if (isLinkedSharedCode(fp.code)) {
        const op = fp.page ^ 1;
        const oBefore = getGlyphBytes(state.selfRom, op, fp.code);
        const oOff = glyphOffset(op, fp.code);
        for (let i = 0; i < 8; i++) state.selfRom[oOff + i] = after[i];
        changes.push({ page: op, code: fp.code, before: oBefore, after });
      }
      pushUndoBatch(changes, "選択範囲を切り取り");
      state.floatingPaste = null;
      state.selection = null;
      updateDirtyFlag();
      renderAll();
      setStatus("選択範囲を切り取りました");
      return;
    }
    const rect = state.selection || { x: 0, y: 0, w: 8, h: 8 };
    const before = getGlyphBytes(state.selfRom, state.selectedPage, state.selectedCode);
    state.clipboardRect = extractRectFromGlyph(before, rect);
    mutateCurrentGlyph(`切り取り (${rect.w}x${rect.h})`, (bytes8) => {
      for (let dy = 0; dy < rect.h; dy++) {
        for (let dx = 0; dx < rect.w; dx++) {
          setPixelInBytes(bytes8, rect.x + dx, rect.y + dy, 0);
        }
      }
    });
    setStatus(`範囲 (${rect.w}x${rect.h}) を切り取りました`);
  }

  function pasteClipboardRect() {
    if (!state.clipboardRect) {
      setStatus("クリップボードが空です");
      return;
    }
    commitFloatingIfActive();
    const p = state.selectedPage;
    const c = state.selectedCode;
    const baseBefore = getGlyphBytes(state.selfRom, p, c);
    const startX = state.selection ? state.selection.x : 0;
    const startY = state.selection ? state.selection.y : 0;
    state.floatingPaste = {
      page: p,
      code: c,
      x: startX,
      y: startY,
      w: state.clipboardRect.w,
      h: state.clipboardRect.h,
      pixels: new Uint8Array(state.clipboardRect.pixels),
      baseBefore,
    };
    state.selection = { x: startX, y: startY, w: state.clipboardRect.w, h: state.clipboardRect.h };
    renderEditorArea();
    setStatus("貼り付け中: ドラッグ/矢印で移動、Enterで確定、Escで取消");
  }

  function deleteSelection() {
    if (state.floatingPaste) {
      const fp = state.floatingPaste;
      const after = getGlyphBytes(state.selfRom, fp.page, fp.code);
      const changes = [{ page: fp.page, code: fp.code, before: fp.baseBefore, after }];
      if (isLinkedSharedCode(fp.code)) {
        const op = fp.page ^ 1;
        const oBefore = getGlyphBytes(state.selfRom, op, fp.code);
        const oOff = glyphOffset(op, fp.code);
        for (let i = 0; i < 8; i++) state.selfRom[oOff + i] = after[i];
        changes.push({ page: op, code: fp.code, before: oBefore, after });
      }
      pushUndoBatch(changes, "選択範囲消去");
      state.floatingPaste = null;
      state.selection = null;
      updateDirtyFlag();
      renderAll();
      return;
    }
    const rect = state.selection || { x: 0, y: 0, w: 8, h: 8 };
    mutateCurrentGlyph(`範囲消去 (${rect.w}x${rect.h})`, (bytes8) => {
      for (let dy = 0; dy < rect.h; dy++) {
        for (let dx = 0; dx < rect.w; dx++) {
          setPixelInBytes(bytes8, rect.x + dx, rect.y + dy, 0);
        }
      }
    });
  }

  function shiftGlyphOrSelection(dx, dy) {
    if (state.floatingPaste) {
      state.floatingPaste.x = Math.max(-7, Math.min(7, state.floatingPaste.x + dx));
      state.floatingPaste.y = Math.max(-7, Math.min(7, state.floatingPaste.y + dy));
      state.selection = {
        x: state.floatingPaste.x,
        y: state.floatingPaste.y,
        w: state.floatingPaste.w,
        h: state.floatingPaste.h,
      };
      renderEditorArea();
      return;
    }

    if (state.selection) {
      liftSelectionToFloating();
      shiftGlyphOrSelection(dx, dy);
      return;
    }

    const wrap = state.wrapShift;
    mutateCurrentGlyph(`全体移動 (${dx},${dy})`, (bytes8) => {
      const src = new Uint8Array(bytes8);
      bytes8.fill(0);
      for (let y = 0; y < 8; y++) {
        for (let x = 0; x < 8; x++) {
          const sx = wrap ? ((x - dx + 8) % 8) : (x - dx);
          const sy = wrap ? ((y - dy + 8) % 8) : (y - dy);
          if (sx >= 0 && sx < 8 && sy >= 0 && sy < 8) {
            const bit = (src[sy] >> (7 - sx)) & 1;
            setPixelInBytes(bytes8, x, y, bit);
          }
        }
      }
    });
  }

  function transformCurrentGlyph(mode) {
    commitFloatingIfActive();
    const rect = state.selection || { x: 0, y: 0, w: 8, h: 8 };
    mutateCurrentGlyph(`変形: ${mode}`, (bytes8) => {
      const src = new Uint8Array(bytes8);
      if (mode === "rotate" && rect.w === rect.h) {
        const n = rect.w;
        for (let dy = 0; dy < n; dy++) {
          for (let dx = 0; dx < n; dx++) {
            const bit = (src[rect.y + dy] >> (7 - (rect.x + dx))) & 1;
            setPixelInBytes(bytes8, rect.x + (n - 1 - dy), rect.y + dx, bit);
          }
        }
        return;
      }
      for (let dy = 0; dy < rect.h; dy++) {
        for (let dx = 0; dx < rect.w; dx++) {
          const sx = mode === "flipH" ? rect.x + (rect.w - 1 - dx) : rect.x + dx;
          const sy = mode === "flipV" ? rect.y + (rect.h - 1 - dy) : rect.y + dy;
          let bit = (src[sy] >> (7 - sx)) & 1;
          if (mode === "invert") bit ^= 1;
          if (mode === "clear") bit = 0;
          setPixelInBytes(bytes8, rect.x + dx, rect.y + dy, bit);
        }
      }
    });
  }

  // Rendering: Overview
  function visiblePages() {
    if (state.pageView === "0") return [0];
    if (state.pageView === "1") return [1];
    return [0, 1];
  }

  function renderOverviewOne(canvas, rom, isSelf) {
    const pages = visiblePages();
    const zoom = state.overviewZoom;
    const glyphDraw = 8 * zoom;
    const cellPitch = glyphDraw + 4; // 2px padding/border around each glyph
    const cols = 16;
    const rowsPerPage = 16;
    const gapBetweenPages = pages.length === 2 ? 12 : 0;
    const totalW = cols * cellPitch;
    const totalH = pages.length * rowsPerPage * cellPitch + gapBetweenPages;

    if (canvas.width !== totalW) canvas.width = totalW;
    if (canvas.height !== totalH) canvas.height = totalH;

    const ctx = canvas.getContext("2d");
    ctx.fillStyle = "#090b10";
    ctx.fillRect(0, 0, totalW, totalH);

    if (!rom) {
      ctx.fillStyle = "#64748b";
      ctx.font = "12px system-ui, sans-serif";
      ctx.textAlign = "center";
      ctx.fillText("比較用 4KB FONT.ROM を開くかドロップ", totalW / 2, Math.min(120, totalH / 2));
      return;
    }

    for (let pi = 0; pi < pages.length; pi++) {
      const page = pages[pi];
      const baseY = pi * (rowsPerPage * cellPitch + gapBetweenPages);

      for (let code = 0; code < GLYPHS_PER_PAGE; code++) {
        const gx = code % 16;
        const gy = (code / 16) | 0;
        const cx = gx * cellPitch;
        const cy = baseY + gy * cellPitch;

        const isSelected = page === state.selectedPage && code === state.selectedCode;
        const hasDiff = state.showDiffOverview && state.refRom && !glyphsEqual(state.selfRom, state.refRom, page, code);
        const isEdited = isSelf && !glyphsEqual(state.selfRom, state.baselineRom, page, code);

        ctx.fillStyle = isSelected ? "#172554" : "#000000";
        ctx.fillRect(cx + 1, cy + 1, cellPitch - 2, cellPitch - 2);

        const off = glyphOffset(page, code);
        ctx.fillStyle = isSelected ? "#67e8f9" : "#f1f5f9";
        for (let row = 0; row < 8; row++) {
          const byte = rom[off + row];
          if (byte === 0) continue;
          for (let col = 0; col < 8; col++) {
            if ((byte & (0x80 >> col)) !== 0) {
              ctx.fillRect(cx + 2 + col * zoom, cy + 2 + row * zoom, zoom, zoom);
            }
          }
        }

        if (hasDiff) {
          ctx.strokeStyle = "#f59e0b";
          ctx.lineWidth = 1;
          ctx.strokeRect(cx + 0.5, cy + 0.5, cellPitch - 1, cellPitch - 1);
        }
        if (isEdited) {
          ctx.fillStyle = "#22c55e";
          ctx.fillRect(cx + cellPitch - 5, cy + 1, 4, 4);
        }
        if (isSelected) {
          ctx.strokeStyle = "#22d3ee";
          ctx.lineWidth = 2;
          ctx.strokeRect(cx + 1, cy + 1, cellPitch - 2, cellPitch - 2);
        }
      }
    }
  }

  function updateDiffCounter() {
    if (!state.refRom) {
      $("diffCountBadge").textContent = "差分: -";
      return;
    }
    const pages = visiblePages();
    let count = 0;
    for (const p of pages) {
      for (let c = 0; c < GLYPHS_PER_PAGE; c++) {
        if (!glyphsEqual(state.selfRom, state.refRom, p, c)) count++;
      }
    }
    $("diffCountBadge").textContent = `差分: ${count} / ${pages.length * 256}`;
  }

  function renderOverviews() {
    renderOverviewOne($("selfOverviewCanvas"), state.selfRom, true);
    renderOverviewOne($("refOverviewCanvas"), state.refRom, false);
    updateDiffCounter();
  }

  // Rendering: Single 8x8 Grid
  function getEffectiveSelfGlyphBytes() {
    const p = state.selectedPage;
    const c = state.selectedCode;
    const bytes = getGlyphBytes(state.selfRom, p, c);
    if (state.floatingPaste && state.floatingPaste.page === p && state.floatingPaste.code === c) {
      const fp = state.floatingPaste;
      for (let dy = 0; dy < fp.h; dy++) {
        for (let dx = 0; dx < fp.w; dx++) {
          const tx = fp.x + dx;
          const ty = fp.y + dy;
          if (tx < 0 || tx >= 8 || ty < 0 || ty >= 8) continue;
          const v = fp.pixels[dy * fp.w + dx];
          if (state.transparentPaste && v === 0) continue;
          setPixelInBytes(bytes, tx, ty, v);
        }
      }
    }
    return bytes;
  }

  function draw8x8GridCanvas(canvas, bytes8, options) {
    const size = canvas.width; // 320
    const cell = size / 8; // 40
    const ctx = canvas.getContext("2d");
    ctx.fillStyle = "#000000";
    ctx.fillRect(0, 0, size, size);

    if (!bytes8) {
      ctx.fillStyle = "#64748b";
      ctx.font = "13px system-ui, sans-serif";
      ctx.textAlign = "center";
      ctx.fillText("参照ROM未読込", size / 2, size / 2);
      return;
    }

    // Ghost overlay on self editor
    if (options.ghostBytes) {
      ctx.fillStyle = "rgba(6, 182, 212, 0.22)";
      for (let y = 0; y < 8; y++) {
        for (let x = 0; x < 8; x++) {
          if ((options.ghostBytes[y] >> (7 - x)) & 1) {
            ctx.fillRect(x * cell, y * cell, cell, cell);
          }
        }
      }
    }

    // Pixels
    for (let y = 0; y < 8; y++) {
      for (let x = 0; x < 8; x++) {
        const on = (bytes8[y] >> (7 - x)) & 1;
        if (on) {
          ctx.fillStyle = options.pixelColor || "#f8fafc";
          ctx.fillRect(x * cell, y * cell, cell, cell);
        }
        if (options.diffAgainst) {
          const refOn = (options.diffAgainst[y] >> (7 - x)) & 1;
          if (on !== refOn) {
            ctx.fillStyle = on ? "rgba(245, 158, 11, 0.9)" : "rgba(245, 158, 11, 0.65)";
            ctx.fillRect(x * cell + 3, y * cell + 3, 7, 7);
          }
        }
      }
    }

    // Grid lines
    if (state.showGrid) {
      ctx.strokeStyle = "#263042";
      ctx.lineWidth = 1;
      for (let i = 1; i < 8; i++) {
        const pos = i * cell + 0.5;
        ctx.beginPath();
        ctx.moveTo(pos, 0);
        ctx.lineTo(pos, size);
        ctx.moveTo(0, pos);
        ctx.lineTo(size, pos);
        ctx.stroke();
      }
    }

    if (state.showCenterGuide) {
      ctx.strokeStyle = "rgba(56, 189, 248, 0.35)";
      ctx.lineWidth = 1;
      const mid = 4 * cell + 0.5;
      ctx.beginPath();
      ctx.moveTo(mid, 0);
      ctx.lineTo(mid, size);
      ctx.moveTo(0, mid);
      ctx.lineTo(size, mid);
      ctx.stroke();
    }

    // Hover highlight
    if (options.hoverCell) {
      ctx.strokeStyle = "rgba(255, 255, 255, 0.45)";
      ctx.lineWidth = 2;
      ctx.strokeRect(options.hoverCell.x * cell + 1, options.hoverCell.y * cell + 1, cell - 2, cell - 2);
    }

    // Selection or Floating Paste border
    if (options.selection) {
      const r = options.selection;
      ctx.save();
      ctx.strokeStyle = options.isFloating ? "#22c55e" : "#facc15";
      ctx.lineWidth = 2.5;
      ctx.setLineDash([6, 4]);
      ctx.strokeRect(r.x * cell + 1.5, r.y * cell + 1.5, r.w * cell - 3, r.h * cell - 3);
      ctx.restore();
    }
  }

  function drawActualSmall(canvas, bytes8, scale, fgColor = "#ffffff") {
    const ctx = canvas.getContext("2d");
    ctx.fillStyle = "#000000";
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    if (!bytes8) return;
    ctx.fillStyle = fgColor;
    for (let y = 0; y < 8; y++) {
      for (let x = 0; x < 8; x++) {
        if ((bytes8[y] >> (7 - x)) & 1) {
          ctx.fillRect(x * scale, y * scale, scale, scale);
        }
      }
    }
  }

  function renderEditorArea() {
    const p = state.selectedPage;
    const c = state.selectedCode;
    const hex = c.toString(16).toUpperCase().padStart(2, "0");
    const label = getGlyphLabel(p, c);
    $("currentGlyphBadge").textContent = `P${p} $${hex}${label ? ` [${label}]` : ""}`;
    $("linkedGlyphBadge").classList.toggle("hidden", !isLinkedSharedCode(c));

    const selfBytes = getEffectiveSelfGlyphBytes();
    const refBytes = state.refRom ? getGlyphBytes(state.refRom, p, c) : null;

    draw8x8GridCanvas($("selfGridCanvas"), selfBytes, {
      ghostBytes: state.showGhost ? refBytes : null,
      diffAgainst: state.showDiffPixel ? refBytes : null,
      hoverCell: state.hoverCell,
      selection: state.floatingPaste
        ? { x: state.floatingPaste.x, y: state.floatingPaste.y, w: state.floatingPaste.w, h: state.floatingPaste.h }
        : state.selection,
      isFloating: Boolean(state.floatingPaste),
      pixelColor: "#f8fafc",
    });

    draw8x8GridCanvas($("refGridCanvas"), refBytes, {
      pixelColor: "#a5f3fc",
    });

    drawActualSmall($("self1x"), selfBytes, 1);
    drawActualSmall($("self2x"), selfBytes, 2);
    drawActualSmall($("self4x"), selfBytes, 4);
    drawActualSmall($("ref1x"), refBytes, 1, "#a5f3fc");
    drawActualSmall($("ref2x"), refBytes, 2, "#a5f3fc");
    drawActualSmall($("ref4x"), refBytes, 4, "#a5f3fc");

    if (refBytes) {
      const xorBytes = new Uint8Array(8);
      let diffPx = 0;
      for (let y = 0; y < 8; y++) {
        xorBytes[y] = selfBytes[y] ^ refBytes[y];
        for (let x = 0; x < 8; x++) if ((xorBytes[y] >> x) & 1) diffPx++;
      }
      drawActualSmall($("xor2x"), xorBytes, 2, "#f59e0b");
      $("glyphDiffBadge").textContent = diffPx === 0 ? "完全一致" : `不一致: ${diffPx} px`;
      $("glyphDiffBadge").style.color = diffPx === 0 ? "#4ade80" : "#fbbf24";
    } else {
      drawActualSmall($("xor2x"), null, 2);
      $("glyphDiffBadge").textContent = "-";
      $("glyphDiffBadge").style.color = "";
    }

    if (state.floatingPaste) {
      const fp = state.floatingPaste;
      $("selectionInfoText").textContent = `貼付中 (${fp.x},${fp.y}) ${fp.w}x${fp.h}`;
    } else if (state.selection) {
      const s = state.selection;
      $("selectionInfoText").textContent = `選択 (${s.x},${s.y}) ${s.w}x${s.h}`;
    } else {
      $("selectionInfoText").textContent = "";
    }

    // Code strip
    const rows = [];
    const hexes = [];
    for (let y = 0; y < 8; y++) {
      let s = "";
      for (let x = 0; x < 8; x++) s += ((selfBytes[y] >> (7 - x)) & 1) ? "#" : ".";
      rows.push(`"${s}"`);
      hexes.push(`$${selfBytes[y].toString(16).toUpperCase().padStart(2, "0")}`);
    }
    $("codePreview").textContent = `0x${hex}: [${rows.join(", ")}],\nBytes: ${hexes.join(" ")}`;
  }

  // Text Strip Compare Rendering
  function decodePreviewLines(text) {
    const lines = text.replace(/\r/g, "").split("\n");
    return lines.map((line) => {
      const codes = [];
      for (let i = 0; i < line.length; i++) {
        const ch = line[i];
        const mapped = UNICODE_TO_MZ.get(ch);
        if (mapped) codes.push(mapped);
        else codes.push([0, 0x00]);
      }
      return codes;
    });
  }

  function renderTextPreviewOne(canvas, rom, lines, scale) {
    const cols = Math.max(1, ...lines.map((l) => l.length));
    const rows = Math.max(1, lines.length);
    const pad = 4 * scale;
    const w = cols * 8 * scale + pad * 2;
    const h = rows * 8 * scale + pad * 2;
    if (canvas.width !== w) canvas.width = w;
    if (canvas.height !== h) canvas.height = h;

    const palette = {
      cyan: { bg: "#000000", fg: "#00ffff" },
      white: { bg: "#000000", fg: "#ffffff" },
      yellow: { bg: "#000000", fg: "#ffff00" },
      blue: { bg: "#0000dd", fg: "#ffffff" },
    }[state.previewColor] || { bg: "#000000", fg: "#ffffff" };

    const ctx = canvas.getContext("2d");
    ctx.fillStyle = palette.bg;
    ctx.fillRect(0, 0, w, h);

    if (!rom) {
      ctx.fillStyle = "#64748b";
      ctx.font = "11px system-ui";
      ctx.fillText("参照ROM未読込", pad, 16);
      return;
    }

    ctx.fillStyle = palette.fg;
    for (let r = 0; r < lines.length; r++) {
      const line = lines[r];
      for (let c = 0; c < line.length; c++) {
        const [page, code] = line[c];
        const off = glyphOffset(page, code);
        const gx = pad + c * 8 * scale;
        const gy = pad + r * 8 * scale;
        for (let py = 0; py < 8; py++) {
          const byte = rom[off + py];
          if (byte === 0) continue;
          for (let px = 0; px < 8; px++) {
            if ((byte & (0x80 >> px)) !== 0) {
              ctx.fillRect(gx + px * scale, gy + py * scale, scale, scale);
            }
          }
        }
      }
    }
  }

  function renderTextPreview() {
    const lines = decodePreviewLines($("previewTextInput").value);
    const scale = state.previewScale;
    renderTextPreviewOne($("selfTextCanvas"), state.selfRom, lines, scale);
    renderTextPreviewOne($("refTextCanvas"), state.refRom, lines, scale);
  }

  function renderAll() {
    renderOverviews();
    renderEditorArea();
    renderTextPreview();
  }

  // Navigation & selection helpers
  function syncPageUiIfNeeded() {
    if (state.pageView !== "all" && Number(state.pageView) !== state.selectedPage) {
      state.pageView = String(state.selectedPage);
      document.querySelectorAll(".seg-btn").forEach((b) => {
        b.classList.toggle("active", b.dataset.page === state.pageView);
      });
    }
  }

  function selectGlyph(page, code) {
    commitFloatingIfActive();
    state.selectedPage = page;
    state.selectedCode = code & 0xff;
    state.selection = null;
    syncPageUiIfNeeded();
    renderOverviews();
    renderEditorArea();
  }

  function stepGlyph(delta) {
    let idx = state.selectedPage * 256 + state.selectedCode + delta;
    if (idx < 0) idx += 512;
    if (idx >= 512) idx -= 512;
    selectGlyph((idx >> 8) & 1, idx & 0xff);
  }

  function jumpDiff(dir) {
    if (!state.refRom) {
      setStatus("参照ROMが読み込まれていません");
      return;
    }
    const startIdx = state.selectedPage * 256 + state.selectedCode;
    for (let step = 1; step <= 512; step++) {
      const idx = (startIdx + dir * step + 512) % 512;
      const p = (idx >> 8) & 1;
      const c = idx & 0xff;
      if (state.pageView !== "all" && String(p) !== state.pageView) continue;
      if (!glyphsEqual(state.selfRom, state.refRom, p, c)) {
        selectGlyph(p, c);
        setStatus(`差分グリフ P${p} $${c.toString(16).toUpperCase().padStart(2, "0")} に移動`);
        return;
      }
    }
    setStatus("表示中のページに差分はありません");
  }

  // Hit-testing on Overview Canvas
  function overviewHitTest(canvas, evt) {
    const rect = canvas.getBoundingClientRect();
    const x = ((evt.clientX - rect.left) * canvas.width) / rect.width;
    const y = ((evt.clientY - rect.top) * canvas.height) / rect.height;
    const cellPitch = 8 * state.overviewZoom + 4;
    const pages = visiblePages();
    const pageHeight = 16 * cellPitch;
    const gap = 12;

    for (let pi = 0; pi < pages.length; pi++) {
      const baseY = pi * (pageHeight + gap);
      if (y >= baseY && y < baseY + pageHeight) {
        const gx = Math.floor(x / cellPitch);
        const gy = Math.floor((y - baseY) / cellPitch);
        if (gx >= 0 && gx < 16 && gy >= 0 && gy < 16) {
          return { page: pages[pi], code: gy * 16 + gx };
        }
      }
    }
    return null;
  }

  function canvasCellFromEvent(canvas, evt) {
    const rect = canvas.getBoundingClientRect();
    const x = Math.floor(((evt.clientX - rect.left) / rect.width) * 8);
    const y = Math.floor(((evt.clientY - rect.top) / rect.height) * 8);
    return {
      x: Math.max(0, Math.min(7, x)),
      y: Math.max(0, Math.min(7, y)),
    };
  }

  // Server & File I/O
  async function loadInitialState() {
    loadSavedPreferences();
    restoreRefFromLocalStorage();

    try {
      const res = await fetch("/api/state");
      if (res.ok) {
        const data = await res.json();
        state.hasServer = true;
        state.selfPath = data.romPath || "roms/FONT.ROM";
        state.labels = data.labels || {};
        const bytes = base64ToBytes(data.romBase64);
        if (bytes.length === ROM_SIZE) {
          state.selfRom = bytes;
          state.baselineRom = new Uint8Array(bytes);
        }
        $("selfFileLabel").textContent = state.selfPath;
        setStatus(`読込完了: ${state.selfPath} (4,096 B)`);
      }
    } catch (_) {
      state.hasServer = false;
      $("saveRomBtn").disabled = true;
      $("syncGenFontBtn").disabled = true;
      setStatus("オフラインモード: 「開く」で FONT.ROM を読み込んでください");
    }

    updateDirtyFlag();
    updateUndoButtons();
    renderAll();
  }

  async function saveRomToServer() {
    commitFloatingIfActive();
    if (!state.hasServer) {
      downloadSelfRom();
      return;
    }
    if (state.selfPath === "roms/FONT.ROM") {
      await syncGenFont();
      return;
    }
    try {
      const res = await fetch("/api/save-rom", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          path: state.selfPath,
          romBase64: bytesToBase64(state.selfRom),
        }),
      });
      const data = await res.json();
      if (!res.ok) throw new Error(data.error || "保存に失敗しました");
      state.baselineRom = new Uint8Array(state.selfRom);
      updateDirtyFlag();
      renderOverviews();
      setStatus(`保存しました: ${state.selfPath} (${data.bytes} B)`);
    } catch (err) {
      setStatus(`保存エラー: ${err.message}`);
    }
  }

  async function syncGenFont() {
    commitFloatingIfActive();
    if (!state.hasServer) {
      setStatus("ローカルサーバー起動時のみ gen_font.py 同期が使えます");
      return;
    }
    try {
      const res = await fetch("/api/sync-gen-font", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ romBase64: bytesToBase64(state.selfRom) }),
      });
      const data = await res.json();
      if (!res.ok) throw new Error(data.error || "同期エラー");
      state.baselineRom = new Uint8Array(state.selfRom);
      updateDirtyFlag();
      renderOverviews();
      setStatus(
        `FONT.ROM 保存＋src/gen_font.py 同期完了 (追加P0:${data.extraPage0}, P1:${data.extraPage1})`
      );
    } catch (err) {
      setStatus(`同期エラー: ${err.message}`);
    }
  }

  function downloadSelfRom() {
    commitFloatingIfActive();
    const blob = new Blob([state.selfRom], { type: "application/octet-stream" });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = "FONT.ROM";
    a.click();
    URL.revokeObjectURL(a.href);
    setStatus("FONT.ROM をダウンロードしました");
  }

  function loadRomFile(file, targetSide) {
    if (!file) return;
    const reader = new FileReader();
    reader.onload = () => {
      const bytes = new Uint8Array(reader.result);
      if (bytes.length !== ROM_SIZE) {
        setStatus(`エラー: FONT.ROM は 4,096 bytes である必要があります (${file.name}: ${bytes.length} B)`);
        return;
      }
      if (targetSide === "self") {
        commitFloatingIfActive();
        state.selfRom = bytes;
        state.baselineRom = new Uint8Array(bytes);
        state.undoStack.length = 0;
        state.redoStack.length = 0;
        updateUndoButtons();
        updateDirtyFlag();
        $("selfFileLabel").textContent = file.name;
        setStatus(`自作側へ読込: ${file.name}`);
      } else {
        state.refRom = bytes;
        state.refName = file.name;
        $("refFileName").textContent = file.name;
        $("refStatusCaption").textContent = file.name;
        try {
          localStorage.setItem(REF_STORAGE_KEY, bytesToBase64(bytes));
          localStorage.setItem(REF_NAME_STORAGE_KEY, file.name);
        } catch (_) {}
        setStatus(`参照側へ読込: ${file.name}`);
      }
      renderAll();
    };
    reader.readAsArrayBuffer(file);
  }

  function restoreRefFromLocalStorage() {
    try {
      const b64 = localStorage.getItem(REF_STORAGE_KEY);
      const name = localStorage.getItem(REF_NAME_STORAGE_KEY);
      if (!b64) return;
      const bytes = base64ToBytes(b64);
      if (bytes.length === ROM_SIZE) {
        state.refRom = bytes;
        state.refName = name || "cached_ref.rom";
        $("refFileName").textContent = state.refName;
        $("refStatusCaption").textContent = state.refName;
      }
    } catch (_) {}
  }

  function savePreferences() {
    try {
      localStorage.setItem(
        PREFS_STORAGE_KEY,
        JSON.stringify({
          overviewZoom: state.overviewZoom,
          showDiffOverview: state.showDiffOverview,
          showGrid: state.showGrid,
          showCenterGuide: state.showCenterGuide,
          showGhost: state.showGhost,
          showDiffPixel: state.showDiffPixel,
          wrapShift: state.wrapShift,
          transparentPaste: state.transparentPaste,
          linkShared: state.linkShared,
          linkGraphics: state.linkGraphics,
          previewColor: state.previewColor,
          previewScale: state.previewScale,
        })
      );
    } catch (_) {}
  }

  function loadSavedPreferences() {
    try {
      const raw = localStorage.getItem(PREFS_STORAGE_KEY);
      if (!raw) return;
      const p = JSON.parse(raw);
      if (p.overviewZoom) state.overviewZoom = Number(p.overviewZoom);
      if (typeof p.showDiffOverview === "boolean") state.showDiffOverview = p.showDiffOverview;
      if (typeof p.showGrid === "boolean") state.showGrid = p.showGrid;
      if (typeof p.showCenterGuide === "boolean") state.showCenterGuide = p.showCenterGuide;
      if (typeof p.showGhost === "boolean") state.showGhost = p.showGhost;
      if (typeof p.showDiffPixel === "boolean") state.showDiffPixel = p.showDiffPixel;
      if (typeof p.wrapShift === "boolean") state.wrapShift = p.wrapShift;
      if (typeof p.transparentPaste === "boolean") state.transparentPaste = p.transparentPaste;
      if (typeof p.linkShared === "boolean") state.linkShared = p.linkShared;
      if (typeof p.linkGraphics === "boolean") state.linkGraphics = p.linkGraphics;
      if (p.previewColor) state.previewColor = p.previewColor;
      if (p.previewScale) state.previewScale = Number(p.previewScale);

      $("overviewZoomSelect").value = String(state.overviewZoom);
      $("showDiffOverviewChk").checked = state.showDiffOverview;
      $("gridChk").checked = state.showGrid;
      $("centerGuideChk").checked = state.showCenterGuide;
      $("ghostChk").checked = state.showGhost;
      $("diffPixelChk").checked = state.showDiffPixel;
      $("wrapShiftChk").checked = state.wrapShift;
      $("transparentPasteChk").checked = state.transparentPaste;
      $("linkSharedChk").checked = state.linkShared;
      $("linkGraphicsChk").checked = state.linkGraphics;
      $("linkGraphicsChk").disabled = !state.linkShared;
      $("previewColorSelect").value = state.previewColor;
      $("previewScaleSelect").value = String(state.previewScale);
    } catch (_) {}
  }

  // Event wiring
  function setTool(tool) {
    state.tool = tool;
    $("toolPenBtn").classList.toggle("active", tool === "pen");
    $("toolSelectBtn").classList.toggle("active", tool === "select");
  }

  function bindEvents() {
    // Synchronized overview scrolling
    let syncingScroll = false;
    const sScroll = $("selfOverviewScroll");
    const rScroll = $("refOverviewScroll");
    sScroll.addEventListener("scroll", () => {
      if (syncingScroll) return;
      syncingScroll = true;
      rScroll.scrollTop = sScroll.scrollTop;
      rScroll.scrollLeft = sScroll.scrollLeft;
      syncingScroll = false;
    });
    rScroll.addEventListener("scroll", () => {
      if (syncingScroll) return;
      syncingScroll = true;
      sScroll.scrollTop = rScroll.scrollTop;
      sScroll.scrollLeft = rScroll.scrollLeft;
      syncingScroll = false;
    });

    // Overview clicks & hover
    for (const canvas of [$("selfOverviewCanvas"), $("refOverviewCanvas")]) {
      canvas.addEventListener("mousedown", (e) => {
        hideContextMenu();
        if (e.button !== 0) return;
        const hit = overviewHitTest(canvas, e);
        if (hit) selectGlyph(hit.page, hit.code);
      });
      canvas.addEventListener("mousemove", (e) => {
        const hit = overviewHitTest(canvas, e);
        if (hit) {
          const hex = hit.code.toString(16).toUpperCase().padStart(2, "0");
          const lbl = getGlyphLabel(hit.page, hit.code);
          canvas.title = `P${hit.page} $${hex}${lbl ? ` [${lbl}]` : ""}`;
        }
      });
    }

    // Overview right-click context menu on self canvas
    $("selfOverviewCanvas").addEventListener("contextmenu", (e) => {
      e.preventDefault();
      const hit = overviewHitTest($("selfOverviewCanvas"), e);
      if (!hit) return;
      selectGlyph(hit.page, hit.code);
      state.contextTarget = hit;
      const menu = $("gridContextMenu");
      menu.style.left = `${e.clientX}px`;
      menu.style.top = `${e.clientY}px`;
      menu.classList.remove("hidden");
    });

    document.addEventListener("click", (e) => {
      if (!$("gridContextMenu").contains(e.target)) hideContextMenu();
    });

    $("gridContextMenu").addEventListener("click", (e) => {
      const action = e.target.dataset?.action;
      hideContextMenu();
      if (!action) return;
      if (action === "copyGlyph") {
        state.clipboardGlyph = getGlyphBytes(state.selfRom, state.selectedPage, state.selectedCode);
        setStatus("文字丸ごとコピーしました");
      } else if (action === "pasteGlyph") {
        if (!state.clipboardGlyph) {
          setStatus("文字コピーが空です");
          return;
        }
        mutateCurrentGlyph("文字丸ごと貼付", (bytes8) => {
          for (let i = 0; i < 8; i++) bytes8[i] = state.clipboardGlyph[i];
        });
      } else if (action === "clearGlyph") {
        transformCurrentGlyph("clear");
      }
    });

    // Drag & drop ROM files
    function wireDrop(el, side) {
      el.addEventListener("dragover", (e) => {
        e.preventDefault();
        el.classList.add("drag-over");
      });
      el.addEventListener("dragleave", () => el.classList.remove("drag-over"));
      el.addEventListener("drop", (e) => {
        e.preventDefault();
        el.classList.remove("drag-over");
        const f = e.dataTransfer.files?.[0];
        if (f) loadRomFile(f, side);
      });
    }
    wireDrop($("selfDropZone"), "self");
    wireDrop($("refDropZone"), "ref");

    $("selfFileInput").addEventListener("change", (e) => loadRomFile(e.target.files?.[0], "self"));
    $("refFileInput").addEventListener("change", (e) => loadRomFile(e.target.files?.[0], "ref"));
    $("clearRefBtn").addEventListener("click", () => {
      state.refRom = null;
      state.refName = "";
      $("refFileName").textContent = "未読込 (D&D可)";
      $("refStatusCaption").textContent = "未読込";
      try {
        localStorage.removeItem(REF_STORAGE_KEY);
        localStorage.removeItem(REF_NAME_STORAGE_KEY);
      } catch (_) {}
      renderAll();
      setStatus("参照ROMをクリアしました");
    });

    $("saveRomBtn").addEventListener("click", saveRomToServer);
    $("syncGenFontBtn").addEventListener("click", syncGenFont);
    $("downloadRomBtn").addEventListener("click", downloadSelfRom);

    // Page switcher & controls
    document.querySelectorAll(".seg-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.pageView = btn.dataset.page;
        document.querySelectorAll(".seg-btn").forEach((b) => b.classList.toggle("active", b === btn));
        if (state.pageView !== "all") {
          state.selectedPage = Number(state.pageView);
        }
        renderAll();
      });
    });

    $("overviewZoomSelect").addEventListener("change", (e) => {
      state.overviewZoom = Number(e.target.value);
      savePreferences();
      renderOverviews();
    });
    $("showDiffOverviewChk").addEventListener("change", (e) => {
      state.showDiffOverview = e.target.checked;
      savePreferences();
      renderOverviews();
    });
    $("linkSharedChk").addEventListener("change", (e) => {
      state.linkShared = e.target.checked;
      $("linkGraphicsChk").disabled = !state.linkShared;
      savePreferences();
      renderEditorArea();
    });
    $("linkGraphicsChk").addEventListener("change", (e) => {
      state.linkGraphics = e.target.checked;
      savePreferences();
      renderEditorArea();
    });
    $("syncP0ToP1Btn").addEventListener("click", syncSharedPage0ToPage1);
    $("prevDiffBtn").addEventListener("click", () => jumpDiff(-1));
    $("nextDiffBtn").addEventListener("click", () => jumpDiff(1));

    // Search jump
    $("searchInput").addEventListener("keydown", (e) => {
      if (e.key !== "Enter") return;
      const q = e.target.value.trim();
      if (!q) return;
      const hexMatch = q.match(/^\$?([0-9a-fA-F]{1,2})$/);
      if (hexMatch && q.startsWith("$")) {
        selectGlyph(state.selectedPage, parseInt(hexMatch[1], 16));
        return;
      }
      const mapped = UNICODE_TO_MZ.get(q[0]);
      if (mapped) {
        selectGlyph(mapped[0], mapped[1]);
        return;
      }
      // Search label comments
      const upper = q.toUpperCase();
      for (const [k, v] of Object.entries(state.labels)) {
        if (v.toUpperCase().includes(upper)) {
          const [pStr, cStr] = k.split(":");
          selectGlyph(Number(pStr), parseInt(cStr, 16));
          return;
        }
      }
      if (hexMatch) selectGlyph(state.selectedPage, parseInt(hexMatch[1], 16));
    });

    // Glyph nav & buttons
    $("prevGlyphBtn").addEventListener("click", () => stepGlyph(-1));
    $("nextGlyphBtn").addEventListener("click", () => stepGlyph(1));
    $("copyGlyphBtn").addEventListener("click", () => {
      commitFloatingIfActive();
      state.clipboardGlyph = getGlyphBytes(state.selfRom, state.selectedPage, state.selectedCode);
      setStatus("文字丸ごとコピーしました");
    });
    $("pasteGlyphBtn").addEventListener("click", () => {
      if (!state.clipboardGlyph) {
        setStatus("文字コピーが空です");
        return;
      }
      mutateCurrentGlyph("文字丸ごと貼付", (bytes8) => {
        for (let i = 0; i < 8; i++) bytes8[i] = state.clipboardGlyph[i];
      });
    });

    $("undoBtn").addEventListener("click", undo);
    $("redoBtn").addEventListener("click", redo);

    $("toolPenBtn").addEventListener("click", () => setTool("pen"));
    $("toolSelectBtn").addEventListener("click", () => setTool("select"));

    $("cutSelBtn").addEventListener("click", cutSelectionOrGlyph);
    $("copySelBtn").addEventListener("click", copySelectionOrGlyph);
    $("pasteSelBtn").addEventListener("click", pasteClipboardRect);
    $("deleteSelBtn").addEventListener("click", deleteSelection);
    $("selectAllBtn").addEventListener("click", () => {
      commitFloatingIfActive();
      state.selection = { x: 0, y: 0, w: 8, h: 8 };
      setTool("select");
      renderEditorArea();
    });

    $("transparentPasteChk").addEventListener("change", (e) => {
      state.transparentPaste = e.target.checked;
      savePreferences();
      renderEditorArea();
    });

    $("shiftLeftBtn").addEventListener("click", () => shiftGlyphOrSelection(-1, 0));
    $("shiftRightBtn").addEventListener("click", () => shiftGlyphOrSelection(1, 0));
    $("shiftUpBtn").addEventListener("click", () => shiftGlyphOrSelection(0, -1));
    $("shiftDownBtn").addEventListener("click", () => shiftGlyphOrSelection(0, 1));
    $("wrapShiftChk").addEventListener("change", (e) => {
      state.wrapShift = e.target.checked;
      savePreferences();
    });

    $("flipHBtn").addEventListener("click", () => transformCurrentGlyph("flipH"));
    $("flipVBtn").addEventListener("click", () => transformCurrentGlyph("flipV"));
    $("rotateBtn").addEventListener("click", () => transformCurrentGlyph("rotate"));
    $("invertBtn").addEventListener("click", () => transformCurrentGlyph("invert"));
    $("clearBtn").addEventListener("click", () => transformCurrentGlyph("clear"));

    $("gridChk").addEventListener("change", (e) => { state.showGrid = e.target.checked; savePreferences(); renderEditorArea(); });
    $("centerGuideChk").addEventListener("change", (e) => { state.showCenterGuide = e.target.checked; savePreferences(); renderEditorArea(); });
    $("ghostChk").addEventListener("change", (e) => { state.showGhost = e.target.checked; savePreferences(); renderEditorArea(); });
    $("diffPixelChk").addEventListener("change", (e) => { state.showDiffPixel = e.target.checked; savePreferences(); renderEditorArea(); });

    $("copyPythonBtn").addEventListener("click", async () => {
      const hex = state.selectedCode.toString(16).toUpperCase().padStart(2, "0");
      const bytes = getEffectiveSelfGlyphBytes();
      const rows = Array.from(bytes, (b) => {
        let s = "";
        for (let x = 0; x < 8; x++) s += ((b >> (7 - x)) & 1) ? "#" : ".";
        return `"${s}"`;
      });
      const text = `0x${hex}: [${rows.join(", ")}],`;
      try {
        await navigator.clipboard.writeText(text);
        setStatus(`Python配列をコピー: ${text}`);
      } catch (_) {
        setStatus("クリップボードコピーに失敗しました");
      }
    });

    // Text preview events
    $("previewTextInput").addEventListener("input", renderTextPreview);
    $("previewColorSelect").addEventListener("change", (e) => {
      state.previewColor = e.target.value;
      savePreferences();
      renderTextPreview();
    });
    $("previewScaleSelect").addEventListener("change", (e) => {
      state.previewScale = Number(e.target.value);
      savePreferences();
      renderTextPreview();
    });
    const presets = {
      boot: "MZ-1500 OPEN MONITOR   VER 0.3\nBOOT MENU  -  FLOPPY DISK / QUICK DISK / CASSETTE TAPE / SYSTEM MONITOR",
      alpha: "ABCDEFGHIJKLMNOPQRSTUVWXYZ\nabcdefghijklmnopqrstuvwxyz\n0123456789 !\"#$%&'()*+,-./:;<=>?@[]^_",
      kana: "ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉ\nﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜｦﾝﾞﾟｰ｡､｢｣･",
      hira: "あいうえおかきくけこさしすせそたちつてとなにぬねの\nはひふへほまみむめもやゆよらりるれろわをん",
      box: "┌───────────────┐\n│ MZ-1500 BASIC │\n└───────────────┘",
    };
    document.querySelectorAll(".preset-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        $("previewTextInput").value = presets[btn.dataset.preset] || "";
        renderTextPreview();
      });
    });

    // Help modal
    $("helpBtn").addEventListener("click", () => $("helpModal").classList.remove("hidden"));
    $("closeHelpBtn").addEventListener("click", () => $("helpModal").classList.add("hidden"));
    $("helpModal").addEventListener("click", (e) => {
      if (e.target === $("helpModal")) $("helpModal").classList.add("hidden");
    });

    // 8x8 Dot Canvas pointer interactions
    const gridCanvas = $("selfGridCanvas");
    gridCanvas.addEventListener("contextmenu", (e) => e.preventDefault());

    gridCanvas.addEventListener("mousedown", (e) => {
      if (e.button !== 0 && e.button !== 2) return;
      const cell = canvasCellFromEvent(gridCanvas, e);
      const p = state.selectedPage;
      const c = state.selectedCode;

      // Floating paste active: drag inside moves it, click outside commits
      if (state.floatingPaste && e.button === 0) {
        const fp = state.floatingPaste;
        const fpRect = { x: fp.x, y: fp.y, w: fp.w, h: fp.h };
        if (pointInRect(cell.x, cell.y, fpRect)) {
          state.dragState = {
            kind: "moveFloat",
            startCell: cell,
            origX: fp.x,
            origY: fp.y,
          };
          return;
        }
        commitFloatingIfActive();
      }

      // Select mode or Alt+drag -> marquee selection (or drag inside existing selection to lift & move)
      if ((state.tool === "select" || e.altKey) && e.button === 0) {
        if (state.selection && pointInRect(cell.x, cell.y, state.selection) && !e.altKey) {
          liftSelectionToFloating();
          const fp = state.floatingPaste;
          state.dragState = {
            kind: "moveFloat",
            startCell: cell,
            origX: fp.x,
            origY: fp.y,
          };
          renderEditorArea();
          return;
        }
        state.dragState = { kind: "marquee", startCell: cell };
        state.selection = { x: cell.x, y: cell.y, w: 1, h: 1 };
        renderEditorArea();
        return;
      }

      // Pen draw mode (left=1, right=0)
      const val = e.button === 2 ? 0 : 1;
      const before = getGlyphBytes(state.selfRom, p, c);
      const linked = isLinkedSharedCode(c);
      const otherPage = p ^ 1;
      const otherBefore = linked ? getGlyphBytes(state.selfRom, otherPage, c) : null;
      state.dragState = {
        kind: "paint",
        val,
        page: p,
        code: c,
        before,
        linked,
        otherPage,
        otherBefore,
      };
      const off = glyphOffset(p, c);
      const bytes8 = state.selfRom.subarray(off, off + 8);
      setPixelInBytes(bytes8, cell.x, cell.y, val);
      if (linked) {
        const otherOff = glyphOffset(otherPage, c);
        const otherBytes8 = state.selfRom.subarray(otherOff, otherOff + 8);
        setPixelInBytes(otherBytes8, cell.x, cell.y, val);
      }
      renderAll();
    });

    window.addEventListener("mousemove", (e) => {
      const rect = gridCanvas.getBoundingClientRect();
      const inside = e.clientX >= rect.left && e.clientX <= rect.right && e.clientY >= rect.top && e.clientY <= rect.bottom;
      if (inside) {
        state.hoverCell = canvasCellFromEvent(gridCanvas, e);
        $("cursorCoordText").textContent = `x:${state.hoverCell.x} y:${state.hoverCell.y}`;
      } else if (state.hoverCell) {
        state.hoverCell = null;
        $("cursorCoordText").textContent = "x:- y:-";
      }

      if (!state.dragState) {
        if (inside) renderEditorArea();
        return;
      }

      const cell = canvasCellFromEvent(gridCanvas, e);
      if (state.dragState.kind === "paint") {
        const off = glyphOffset(state.dragState.page, state.dragState.code);
        const bytes8 = state.selfRom.subarray(off, off + 8);
        setPixelInBytes(bytes8, cell.x, cell.y, state.dragState.val);
        if (state.dragState.linked) {
          const otherOff = glyphOffset(state.dragState.otherPage, state.dragState.code);
          const otherBytes8 = state.selfRom.subarray(otherOff, otherOff + 8);
          setPixelInBytes(otherBytes8, cell.x, cell.y, state.dragState.val);
        }
        renderAll();
      } else if (state.dragState.kind === "marquee") {
        state.selection = normalizeRect(state.dragState.startCell.x, state.dragState.startCell.y, cell.x, cell.y);
        renderEditorArea();
      } else if (state.dragState.kind === "moveFloat" && state.floatingPaste) {
        const dx = cell.x - state.dragState.startCell.x;
        const dy = cell.y - state.dragState.startCell.y;
        state.floatingPaste.x = Math.max(-7, Math.min(7, state.dragState.origX + dx));
        state.floatingPaste.y = Math.max(-7, Math.min(7, state.dragState.origY + dy));
        state.selection = {
          x: state.floatingPaste.x,
          y: state.floatingPaste.y,
          w: state.floatingPaste.w,
          h: state.floatingPaste.h,
        };
        renderEditorArea();
      }
    });

    window.addEventListener("mouseup", () => {
      if (!state.dragState) return;
      if (state.dragState.kind === "paint") {
        const { page, code, before, linked, otherPage, otherBefore } = state.dragState;
        const after = getGlyphBytes(state.selfRom, page, code);
        const changes = [{ page, code, before, after }];
        if (linked) {
          const otherOff = glyphOffset(otherPage, code);
          for (let i = 0; i < 8; i++) state.selfRom[otherOff + i] = after[i];
          changes.push({ page: otherPage, code, before: otherBefore, after });
        }
        pushUndoBatch(changes, state.dragState.val ? "ドット描画" : "ドット消去");
        updateDirtyFlag();
        renderOverviews();
      }
      state.dragState = null;
    });

    // Keyboard shortcuts
    window.addEventListener("keydown", (e) => {
      const tag = document.activeElement?.tagName;
      const inInput = tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT";

      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "s") {
        e.preventDefault();
        saveRomToServer();
        return;
      }

      if (inInput) return;

      if ((e.ctrlKey || e.metaKey) && e.shiftKey && e.key.toLowerCase() === "c") {
        e.preventDefault();
        state.clipboardGlyph = getGlyphBytes(state.selfRom, state.selectedPage, state.selectedCode);
        setStatus("文字丸ごとコピーしました");
        return;
      }
      if ((e.ctrlKey || e.metaKey) && e.shiftKey && e.key.toLowerCase() === "v") {
        e.preventDefault();
        if (state.clipboardGlyph) {
          mutateCurrentGlyph("文字丸ごと貼付", (b) => { for (let i = 0; i < 8; i++) b[i] = state.clipboardGlyph[i]; });
        }
        return;
      }
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "z") {
        e.preventDefault();
        if (e.shiftKey) redo();
        else undo();
        return;
      }
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "y") {
        e.preventDefault();
        redo();
        return;
      }
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "c") {
        e.preventDefault();
        copySelectionOrGlyph();
        return;
      }
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "x") {
        e.preventDefault();
        cutSelectionOrGlyph();
        return;
      }
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "v") {
        e.preventDefault();
        pasteClipboardRect();
        return;
      }
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "a") {
        e.preventDefault();
        commitFloatingIfActive();
        state.selection = { x: 0, y: 0, w: 8, h: 8 };
        setTool("select");
        renderEditorArea();
        return;
      }

      if (e.key === "Enter" && state.floatingPaste) {
        e.preventDefault();
        commitFloatingIfActive();
        return;
      }
      if (e.key === "Escape") {
        if (!$("helpModal").classList.contains("hidden")) {
          $("helpModal").classList.add("hidden");
          return;
        }
        if (cancelFloatingOrSelection()) e.preventDefault();
        return;
      }
      if (e.key === "Delete" || e.key === "Backspace") {
        if (state.selection || state.floatingPaste) {
          e.preventDefault();
          deleteSelection();
        }
        return;
      }
      if (e.key === "ArrowLeft") { e.preventDefault(); shiftGlyphOrSelection(-1, 0); return; }
      if (e.key === "ArrowRight") { e.preventDefault(); shiftGlyphOrSelection(1, 0); return; }
      if (e.key === "ArrowUp") { e.preventDefault(); shiftGlyphOrSelection(0, -1); return; }
      if (e.key === "ArrowDown") { e.preventDefault(); shiftGlyphOrSelection(0, 1); return; }

      if (e.key === "F8") {
        e.preventDefault();
        jumpDiff(e.shiftKey ? -1 : 1);
        return;
      }

      const k = e.key.toLowerCase();
      if (k === "p") setTool("pen");
      else if (k === "m") setTool("select");
      else if (k === "h") transformCurrentGlyph("flipH");
      else if (k === "v") transformCurrentGlyph("flipV");
      else if (k === "r") transformCurrentGlyph("rotate");
      else if (k === "i") transformCurrentGlyph("invert");
      else if (e.key === "[") stepGlyph(-1);
      else if (e.key === "]") stepGlyph(1);
    });
  }

  function hideContextMenu() {
    $("gridContextMenu").classList.add("hidden");
  }

  bindEvents();
  loadInitialState();
})();
