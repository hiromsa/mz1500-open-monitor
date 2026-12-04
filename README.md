# mz1500-open-monitor

シャープ MZ-1500 用の**クリーンルーム互換モニタ ROM（＋自作 CG フォント ROM）**です。
仕様資料と自作エミュレータ上のブラックボックス検証だけを根拠に新規に書き起こした実装で、**商用利用・同人ハードウェアへの組み込みが可能なライセンス（MIT）**で公開しています。

> 本プロジェクトはシャープ株式会社とは無関係の独自実装です。「MZ-1500用」「MZ-1500互換」は対象機種を示す説明的表記です。

---

## 特徴と目的

MZ-1500 向け互換モニタは従来から存在していましたが、非営利限定ライセンスや既存ソフトウェアへのパッチ配布などの制約から、販売ハードウェアやスタンドアロン環境へ自由に組み込める形態がありませんでした。
本プロジェクトは、純正 ROM イメージを一切含まない完全自作の 3-ROM セットを **MIT ライセンス（商用・組み込み・改変・再配布可、無保証）** で提供します。

---

## ROM 構成（[roms/](roms/)）

| ROM | 純正相当型番 | サイズ | メモリ配置 | 内容 | ソース |
|---|---|---|---|---|---|
| 第1モニタ | 1Z-009B 相当 | 4 KB | `$0000–$0FFF` | コールドスタート入口、公開サブルーチン、CMT、サウンド・タイマ、5Z001 互換契約 | [src/monitor_ipl.asm](src/monitor_ipl.asm) |
| 第2モニタ | 9Z-502M 相当 | 6 KB（窓） | `$E800–$FFFF` | ブートチェーン、メニュー／コマンドモニタ、`QDIO ($FA00)`、`MZ-1R12` 対応 | [src/monitor_ext.asm](src/monitor_ext.asm) |
| CG フォント | — | 4 KB | — | 512 字（CG-I / CG-II × 8×8 ドット）完全独自デザイン（純正互換は[注意点](docs/COMPATIBILITY.md#4-cg-フォントromsfontromの互換性と注意点)参照） | [src/gen_font.py](src/gen_font.py) |

検証は自作エミュレータ（[hiromsa/mz1500_emulator_csharp](https://github.com/hiromsa/mz1500_emulator_csharp)）にて、上記 3 枚すべてを差し替えて行っています。

---

## 主な実装機能

- **自動ブートチェーン & ブートメニュー**
  - 起動キー判定（`M`: モニタ / `Q`: QD / `C`: CMT / `F`: FD）および **FD → CMOS RAM (`MZ-1R12`) → QD** の自動ブート。
  - ※純正 `9Z-502M` は FD I/F (`MZ-1E05`) 接続＋FD 未挿入時に `MAKE READY FD` で停止しますが、本実装は FD 未挿入時もそのまま `CMOS → QD` へフォールバックして起動します。
- **サブモニタコマンド（`*` プロンプト）**
  - `H`: コマンド一覧 / `X`: ブートメニュー復帰
  - `Q` / `QD` / `QF` / `QS`: QD ブート・ディレクトリ一覧・フォーマット・OBJ 保存
  - `F`: FD ブート / `C`, `L`: CMT ブート（純正 `*L` とメニュー統一の `*C` 両対応）
  - `S` / `V`: CMT セーブ・ベリファイ（`$D000+` および `$D000` 跨ぎ `<= $1000` 中継対応）
  - `EB` / `ES`: `MZ-1R12` 32KB CMOS RAM ボード起動・書込（独自ヘッダ `"R12C&B"` + 16bit 和検証）
  - `D [ADDR]` / `M <ADDR>` / `J <ADDR>`: 16 進 + ASCII ダンプ（省略時継続）・メモリ編集・実行ジャンプ
- **Quick Disk IOCS (`$FA00`)**
  - コマンド `01` Ready・書込保護確認 / `02` Format / `03` Read（`QDPE` 上限検証・`BSD` `$0000` 特例・`HDPT` 更新） / `04` Write（`QDPB=1/2/4/6`、`$D000+` 高域 RAM、`BSD` `$0400` 分割マルチブロック書込） / `05` HDPT クリア / `06` Motor Off。
- **動作確認済みソフト（エミュレータ上）**
  - **MZ-5Z001 BASIC**: 起動〜`INIT`, `DIR`, バイナリ `SAVE`/`LOAD`、ASCII (`BSD`) `SAVE "ASC",A`/`LOAD "ASC",A`, `LIST`, `RUN`, `BEEP`/`MUSIC`、各種文字入力。
  - **市販タイトル等**: `MARIO BROS. Special`, `PAC-MAN`, `GALAGA`, `ROPOKO`（FD `.d88` / QD `.mzt` / CMT `.mzt`）, `迷宮への扉`, `DARK STORM`, `mzbasic` ほか。

> 各コマンド・公開/非公開エントリ・未実装機能・独自仕様の違い・CG フォントの互換範囲については **[互換性・実装状況一覧（docs/COMPATIBILITY.md）](docs/COMPATIBILITY.md)** を参照してください。

---

## クリーンルーム開発方針

- 仕様根拠は「公開ハードウェア仕様・マニュアル」「自作エミュレータ実装」「ブラックボックス計測」に限定。
- 技術書の ROM ソースリストや他互換 ROM（openext 等）のコードは参照・転記しない。
- 純正 ROM イメージや商用ソフトウェアのイメージは本リポジトリに含めない。

---

## ビルド方法

Z80 アセンブラ [sjasmplus](https://github.com/z00m128/sjasmplus) と Python 3 を使用します。

### Windows (PowerShell)
```powershell
.\build.ps1
```

`roms/IPL.ROM`（4,096B）、`roms/EXT.ROM`（6,144B）、`roms/FONT.ROM`（4,096B）を生成し、公開・互換固定エントリアドレスの機械検証を行います（他環境では `sjasmplus` と `python3 src/gen_font.py` を直接実行してください）。

### CG フォントエディタ（開発者向け）
Python 標準ライブラリのみで動作するローカル Web エディタで `roms/FONT.ROM` と `src/gen_font.py` を同時更新できます。
```sh
python tools/font_editor/server.py
```
Windows ではルート直下の `font_editor.bat` からも起動できます（詳細は [tools/font_editor/README.md](tools/font_editor/README.md)）。

---

## リポジトリ構成

```text
README.md            このファイル
LICENSE              MIT ライセンス
build.ps1            Windows 用 3-ROM 一括ビルド＆エントリ検証スクリプト
font_editor.bat      Windows 用フォントエディタ起動スクリプト
roms/                ビルド済みクリーンルーム 3-ROM (IPL.ROM / EXT.ROM / FONT.ROM)
src/                 ROM ソースコード (monitor_ipl.asm / monitor_ext.asm / gen_font.py)
tools/font_editor/   Web CG フォントエディタ（任意比較 ROM との左右比較・P0⇔P1連動対応）
tests/               Z80 回帰テストソース・自作テストハーネス
docs/                互換性一覧・設計・進捗・ロードマップ (COMPATIBILITY.md / DESIGN.md / PROGRESS.md / ROADMAP.md)
knowledge-base/      クリーンルーム仕様資料（I/O マップ・エントリ仕様・BASIC トークン等）
```

詳細は以下を参照してください：
- **互換性・未実装機能一覧**: [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md)
- 設計詳細: [docs/DESIGN.md](docs/DESIGN.md)
- 開発進捗: [docs/PROGRESS.md](docs/PROGRESS.md)
- 今後の予定・残件: [docs/ROADMAP.md](docs/ROADMAP.md)

---

## ライセンス

MIT ライセンスです（[LICENSE](LICENSE)）。著作権表示の保持のみお願いし、無保証（AS-IS）とします。
