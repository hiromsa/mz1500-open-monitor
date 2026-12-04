# 開発進捗サマリ

開発段階ごとの中間ディレクトリ（初期マイルストーンのアーカイブや調査ログ）は Git 履歴に保存し、ここでは公開構成に向けた機能マイルストーン単位の開発経緯と検証結果をまとめます。互換性の詳細は [COMPATIBILITY.md](COMPATIBILITY.md) を参照してください。

---

## 1. 第2モニタ (`EXT.ROM`) 基盤実装 — 完了（2026-12-03）

- ジャンプテーブル（`$E800–$E80D`）、ハード初期化、起動キー判定、FD → CMOS → QD 自動ブートチェーン、QD ロード（`$0000` 特例含む）、FD ブート、メニュー、最小コマンド、QDIO（`01/03/05/06`）を新規実装し、6,144 バイトに収容。
- ブラックボックス計測で確定した主要仕様：`$E800` 先頭バイト `$00` が EXT 在席シグネチャであること、`MZ-1E05` (FD I/F) 接続・FD 未挿入時でも本実装は `CMOS → QD` へフォールバック起動すること、QD 受信は 282T 周期のため後計算 CRC 方式が必要であること、終了時は VRAM 描画維持のため通常マッピングでジャンプすること。

---

## 2. 第1モニタ (`IPL.ROM`) 公開エントリ実装 — 完了（2026-12-03）

- 公開エントリ（`GETL`/`CR`/`PRNT`/`MSG`/`GETKY`/`BRKEY`、CMT `SAVE1`/`SAVE2`/`LOAD1`/`LOAD2`/`VRFY`、`MUSIC`/`TIMST`/`TIMRD`/`BEEP`/`TEMPO`/`MLDSP`、`INKEY$`、`LDAHL`/`LDHLA`）とユーティリティ群を 4,096 バイトに収容。
- `DataRecorder` 側の波形合成バグ修正（エミュレータ側 `commit 1fae29d`）と並行して CMT 長ブロック（200B/929B）チェックサム照合および KB エラッタ 2 件を確定。

---

## 3. 5Z001 BASIC 互換・市販ソフト互換強化 — 完了（2026-12-03）

- 5Z001 BASIC がハングしていた真因（8253/8255 初期化差異ではなく、`1Z-009B` の非公開固定アドレス呼び出し：`BEEP` `$02AE/$02BE`、`?ADCN`/`?DACN` `$0BB9/$0BCE`、キーテーブル `$0BF2–$0D20`）を黒箱トレースで特定し、`IPL.ROM`（4,096B）へテーブル圧縮の上で実装。**5Z001 BASIC が `READY` 到達・コマンド実行成功**。
- 続けて市販タイトル互換として `IPL.ROM` に `PRNT_C` (`$0946`) / `WAIT_VBLK` (`$0DA6`) / `CTRL_D` (`$0DDC`) / `$0018` (`RST 18H`) を実装し、`EXT.ROM` に `$EA0E`/`$EF1D`/`$EF7A`/`$EFB5`/`$F2BB`/`$F318` ピン留め・`CmtBoot`・25行スクロール・`* H/J/D/M/X` およびカラー UI を実装。

---

## 4. クリーンルーム自作 CG フォント (`FONT.ROM`) & Web エディタ — 完了（2026-12-03〜12-05）

- [src/gen_font.py](../src/gen_font.py) により 4,096B の [roms/FONT.ROM](../roms/FONT.ROM)（CG-I / CG-II 計 512 文字）を完全自作し、**純正 ROM 一切不要の自作 3-ROM 構成** を確立。
- [tools/font_editor/](../tools/font_editor/) に任意参照 ROM との左右比較・矩形選択・P0⇔P1 共通グリフ自動連動・`src/gen_font.py` 自動同期検証を備えた Web エディタを追加し、Page 0 / Page 1 の字形をブラッシュアップ。

---

## 5. QD 書込・CMT セーブ・`MZ-1R12`・BSD/高域対応 — 完了（2026-12-03〜12-04）

- **QD 書込・発展対応**：`QDIO ($FA00)` に `02` Format、`04` Write（`QDPB=1/2/4/6`、`$D000+` 中継、`BSD` `$0400` 分割マルチブロック出力）、`cmd03 QDPB=1` の `QDPE` 上限厳密チェック、`QB_BSD` `$0000` 特例、連続読込 `HDPT` 更新修正を実装。
- **CMT・FD 拡充**：`* S` / `* V` で `$D000+` および `$D000` 跨ぎ（`<= $1000`）の `FDSEC ($C000)` 中継ステージングに対応。`FdBoot` の `FD_CPY` を `POKE_HI` バイト転送へ修正。
- **`MZ-1R12` CMOS RAM 対応**：`CmosBoot`（FD → CMOS → QD 自動ブート）、`* ES`（CMT→CMOS 書込、独自ヘッダ `"R12C&B"`＋16bit 和）、`* EB`（CMOS 起動、`$0000` 特例・`$D000+` 対応）を実装。
- **総合検証実績**：
  - 市販タイトル（`MARIO BROS. Special`, `PAC-MAN`, `GALAGA`, `ROPOKO` [FD/QD/CMT], `迷宮への扉`, `DARK STORM`, `mzbasic`）および `5Z001 BASIC`（バイナリ `SAVE`/`LOAD` および ASCII BSD `SAVE "ASC",A`/`LOAD "ASC",A`）の動作を確認。
  - エミュレータ統合 E2E テスト 44 項目および C# 側単体テスト 294 項目が全合格。

---

## 6. 公開向けリポジトリ整理（2026-12-05）

- 開発途上のディレクトリ構成・調査ログを整理し、`src/`・`roms/`・`tests/`・`tools/`・`docs/`・`knowledge-base/` の公開向けレイアウトおよび統合ビルドスクリプト（`build.ps1`）、[COMPATIBILITY.md](COMPATIBILITY.md) へ統合・再編。
