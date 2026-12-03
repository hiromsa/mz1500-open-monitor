# MZ-1500 エミュレータ & 互換モニタROM 実装状況と残件一覧

最終更新: 2026-12-03（QD書込み・CMT録音/書込み・GUI連携・RAMファイル拡張 実装反映後）  
対象リポジトリ:
- エミュレータ側 (`mz1500_emulator_csharp`): `C:\tools\mz1500_emulator_csharp`
- 互換モニタROM側 (`mz1500-open-monitor`): `C:\tools\mz1500-open-monitor`

---

## 全体サマリ（実装済み）

- **エミュレータ側 (`mz1500_emulator_csharp`)**:
  - **Quick Disk**: アプリ終了時（`MainWindow.OnClosed`）の自動 `CloseDisk()` 書き戻し、`SetProtected()`、`CreateBlankQdfBytes(formatted)`（ブランク `.qdf` 生成）、`QD` メニューのライトプロテクト切替／ブランク作成 UI を実装済み。
  - **CMT（データレコーダ）**: `DataRecorder` に 8255 PC1 (`WDATA`) パルス幅計測による PWM → `.mzt` デコーダ（2重ヘッダ照合・チェックサム検証）を実装。GUI に録音ステータス表示・`.mzt` 保存・クリア・Motor Play/Stop・`TapeFastLoad`（早送り）・`TapeAutoKeyEnabled`（ブートメニュー自動 `'C'` 入力）を接続済み。
  - **拡張ハードウェア**: `MZ-1R18`（64KB RAM ファイル：`I/O $EA/$EB`）を `RamFileBoard` として実装・接続済み。
- **モニタROM側 (`mz1500-open-monitor`)**:
  - `phase3/IPL.ROM` (4KB) + `phase3/EXT.ROM` (6KB) + `phase4/FONT.ROM` (4KB) の **完全自作 3-ROM 構成**。
  - **`QDIO ($FA00)` 全主要コマンド実装**: `01` Ready確認、`02` Format、`03` Read、`04` Write（`QDPB=1/2/4`、`$D000+` 高域RAM対応）、`05` HDPT クリア、`06` モータ OFF。`5Z001 BASIC` の `INIT` → `SAVE` → `NEW` → `LOAD` → `LIST` ラウンドトリップを確認済み。
  - **EXT モニタコマンド拡充**: `H` / `J` / `Q` / `QD` / `QF` / `QS` / `F` / `C` / `S` / `V` / `D [ADDR]`（HEX+ASCII・省略時継続）/ `M <ADDR>` / `X`。CMT ブート（`* C`）および CMT セーブ（`* S`）・ベリファイ（`* V`）と C# 側録音の相互ラウンドトリップを確認済み。

---

## 1. C# エミュレータ側 (`mz1500_emulator_csharp`) の残件

### A. Quick Disk (QD) まわり
- 主要機能（終了時自動フラッシュ・ブランク `.qdf` 作成・ライトプロテクト切替）は **実装完了**。

### B. CMT / メディア UI まわり（任意・使い勝手向上）
1. **Tape コントロール／カウンタモーダル UI** (`src/Mz1500.Gui/MainWindow.axaml`)
   - メニューバーのライブ表示（`TapeStatusMenuItem`）と `.mzt` 保存／クリアは実装済み。より詳細な巻き戻し・シークバー等をまとめた専用カウンタウィンドウ（`Coming Soon` 欄の置換え）は任意残件。
2. **D&D / 起動引数での `.mzt` 振り分け選択** (`MainWindow.axaml.cs`)
   - 現状 `.mzt` を D&D・起動引数に渡すと `QuickDisk` に入る。`.mzt` を CMT 側へ挿入する選択肢（設定／Shift押下／確認ダイアログ）は任意残件。

### C. 未実装の拡張オプションハードウェア (`Mz1500Machine.cs`)
- 実装済み：`MZ-1R18`（64KB RAM ファイル：`I/O $EA/$EB`）。
- 残件（必要ソフトが出た場合）：
  1. **`MZ-1R12`（CMOS RAM ボード：`I/O $F8–$FA`, `$AB`）** — `CmosBoot`・`* EB` / `* ES` 用
  2. **プリンタ（`Z80-PIO $FC–$FF` 出力先）** — `* P` や BASIC `LPRINT`/`LIST/P`/`HCOPY` 用
  3. **RS-232C（`$B0–$B3` / `$D0–$D3`）・漢字ROMボード（`$B8/$B9`）・ボイスボード（`$E8`）**

---

## 2. 互換モニタROM側 (`mz1500-open-monitor`) の残件

### A. QD まわり（基本・書込み系は実装済み／発展項目のみ残件）
1. **`QDIO cmd03 / 04` 発展項目**
   - `cmd03` の `QDPE`（期待長）厳密検証、`BSD` 形式での `LOAD=EXEC=$0000` 特例およびマルチブロック `BSD` 書込み (`cmd04`)、`$D000` を跨ぐ `* S` / `* V` ステージング。
2. **モニタ拡張コマンド（任意）**
   - `* QC` / `* QX`（QD→QD コピー／CMT→QD 転送）、`* #`（メモリバンク切替・状態表示）。

### B. CMT 中間エントリ・フォールバック拡張
1. **`IPL.ROM` CMT 中間エントリ `$0436 / $0475 / $04D8 / $04F8`** (`phase3/monitor_ipl.asm`)
   - `MZ-1500_SD` 等の一部実アプリが利用する内部入口。`IPL.ROM` の残余容量が 8 バイトのため、実装時は既存コードの再配置・圧縮が必要。
2. **`IPLMOM`（EXT不在時フォールバックモニタ）拡張**
   - 現在は `* J` のみ（容量次第）。

### C. FD 書込み・オプションブート
1. **FD セクタ書込み / フォーマット (`phase3/monitor_ext.asm`)**
   - 現状は `FdBoot` / `FdReadLsec`（読取のみ）。必要に応じて `MB8876` 書込み手順を追加。
2. **CMOS RAM ボードブート（`CmosBoot` / `* EB` / `* ES`）**
   - 現状はポート `$F8/$AB` の有無確認のみ。C# 側に `MZ-1R12` を実装する段階で追加。

### D. CG フォントの見直し
1. **`phase4/FONT.ROM` の視認性・網羅性ブラッシュアップ** (`phase4/gen_font.py`)
   - ユーザー確認待ち（後続で手動調整予定のため未変更）。セミグラフィック／罫線領域およびカナ細部の調整。
