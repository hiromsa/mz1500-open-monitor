# MZ-1500 エミュレータ & 互換モニタROM 実装状況と残件一覧

最終更新: 2026-12-04（`MZ-1R12` CMOS RAM・D&D `.mzt` 振分・`QDIO` BSDマルチブロック/QDPE上限・CMT `$D000+` 反映後）  
対象リポジトリ:
- エミュレータ側 (`mz1500_emulator_csharp`): `C:\tools\mz1500_emulator_csharp`
- 互換モニタROM側 (`mz1500-open-monitor`): `C:\tools\mz1500-open-monitor`

---

## 全体サマリ（実装済み）

- **エミュレータ側 (`mz1500_emulator_csharp`)**:
  - **Quick Disk**: アプリ終了時（`MainWindow.OnClosed`）の自動 `CloseDisk()` 書き戻し、`SetProtected()`、`CreateBlankQdfBytes(formatted)`（ブランク `.qdf` 生成）、`QD` メニューのライトプロテクト切替／ブランク作成 UI を実装済み。
  - **CMT / メディア振分**: `DataRecorder` に 8255 PC1 (`WDATA`) パルス幅計測による PWM → `.mzt` デコーダ・GUI ステータス表示・保存／クリア・Motor Play/Stop・`TapeFastLoad`・`TapeAutoKeyEnabled` を接続済み。`.mzt` D&D／起動引数での CMT 側挿入オプション `MztDropToTape`（`Settings` UI ＋ D&D 時 `Shift` キー反転）および `.mzf`/`.m12` 読込対応を実装済み。
  - **拡張ハードウェア**: `MZ-1R18`（64KB RAM ファイル：`I/O $EA/$EB`）および `MZ-1R12`（32KB CMOS RAM ボード：`I/O $F8–$FA`、永続化 `cmos_1r12.bin`・Settings UI 有効化/クリア）を実装・接続済み。
- **モニタROM側 (`mz1500-open-monitor`)**:
  - `phase3/IPL.ROM` (4KB) + `phase3/EXT.ROM` (6KB) + `phase4/FONT.ROM` (4KB) の **完全自作 3-ROM 構成**。
  - **`QDIO ($FA00)` 全主要コマンド実装**: `01` Ready確認、`02` Format、`03` Read（`QDPE` 上限厳密検証・BSD `$0000` 特例対応・連続読込時 `HDPT` 正確更新）、`04` Write（`QDPB=1/2/4/6`、`$D000+` 高域RAM・`BSD` `$0400` 分割マルチブロック書込対応）、`05` HDPT クリア、`06` モータ OFF。`5Z001 BASIC` の `SAVE`/`LOAD` および ASCII BSD 形式 `SAVE "ASC",A` / `LOAD "ASC",A` のラウンドトリップを確認済み。
  - **EXT モニタコマンド拡充**: `H` / `J` / `Q` / `QD` / `QF` / `QS` / `F` / `C` / `S` / `V`（`$D000+` および `$D000` 跨ぎ <= `$1000` ステージング対応）/ `EB` / `ES`（`MZ-1R12` `"R12C&B"` 書込・16bit サムチェック・起動、電源投入時自動ブート含む）/ `D [ADDR]`（HEX+ASCII・省略時継続）/ `M <ADDR>` / `X`。

---

## 1. C# エミュレータ側 (`mz1500_emulator_csharp`) の残件

### A. Quick Disk (QD) / MZ-1R12 / メディア振分
- 主要機能（終了時自動フラッシュ・ブランク `.qdf`・ライトプロテクト切替、`MZ-1R12` 32KB CMOS RAM＋永続化・UI、`.mzt` D&D 振分 `MztDropToTape` + `Shift` キー反転）は **実装完了**。

### B. CMT / UI まわり（任意・使い勝手向上）
1. **Tape コントロール／カウンタモーダル UI** (`src/Mz1500.Gui/MainWindow.axaml`)
   - メニューバーのライブ表示（`TapeStatusMenuItem`）と `.mzt` 保存／クリアは実装済み。より詳細な巻き戻し・シークバー等をまとめた専用カウンタウィンドウは任意残件。

### C. 未実装の拡張オプションハードウェア (`Mz1500Machine.cs`)
- 実装済み：`MZ-1R18`（64KB RAM ファイル：`I/O $EA/$EB`）、`MZ-1R12`（32KB CMOS RAM：`I/O $F8–$FA`）。
- 残件（必要ソフトが出た場合）：
  1. **プリンタ（`Z80-PIO $FC–$FF` 出力先）** — `* P` や BASIC `LPRINT`/`LIST/P`/`HCOPY` 用
  2. **RS-232C（`$B0–$B3` / `$D0–$D3`）・漢字ROMボード（`$B8/$B9`）・ボイスボード（`$E8`）**

---

## 2. 互換モニタROM側 (`mz1500-open-monitor`) の残件

### A. モニタ拡張コマンド（任意）
- `* QC` / `* QX`（QD→QD コピー／CMT→QD 転送）、`* #`（メモリバンク切替・状態表示）。
- `BSD` 形式かつ `$D000` 跨ぎの直接起動（現状は非 `$D000` 跨ぎ／`$0000` 特例に対応）。
- CMT `* S`/`* V` の `$1000`（4KB）超 `$D000+` チャンク転送（現状は `<= $1000` を `FDSEC $C000` 経由で中継）。

### B. CMT 中間エントリ・フォールバック拡張
1. **`IPL.ROM` CMT 中間エントリ `$0436 / $0475 / $04D8 / $04F8`** (`phase3/monitor_ipl.asm`)
   - `MZ-1500_SD` 等の一部実アプリが利用する内部入口。`IPL.ROM` の残余容量が 8 バイトのため、実装時は既存コードの再配置・圧縮が必要。
2. **`IPLMOM`（EXT不在時フォールバックモニタ）拡張**
   - 現在は `* J` のみ（容量次第）。

### C. FD 書込み
1. **FD セクタ書込み / フォーマット (`phase3/monitor_ext.asm`)**
   - 現状は `FdBoot` / `FdReadLsec`（読取のみ、`$D000+` ロードを `POKE_HI` バイト単位コピーへ修正済み）。必要に応じて `MB8876` 書込み手順を追加。

### D. CG フォントの見直し
1. **`phase4/FONT.ROM` の視認性・網羅性ブラッシュアップ** (`phase4/gen_font.py` / `tools/font_editor/`)
   - ユーザー調整中（page1 は後日ユーザー見直し予定、page0⇔page1 共通グリフ連動エディタ実装済み）。
