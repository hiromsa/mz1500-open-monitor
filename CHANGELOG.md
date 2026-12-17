# Changelog

本プロジェクトは [Semantic Versioning](https://semver.org/) に準拠してバージョン管理します。

## [Unreleased]

## [0.4.4-beta] - 2026-12-18

### Fixed
- `IPL.ROM` `$0946` (`PRNT_C`) / `PutDisp` で制御コード `$05`（`$F5`）を印字せず CG-I ⇔ CG-II（`$D800` bit 7、英小文字・ひらがなページ）トグルとして処理するように修正（既存の文字色・背景色ビット `0..6` を保持）
- `EXT.ROM` `PutCh` が `$0012` (`PRNT`) 呼び出し後に `$D800` bit 7 を設定するよう修正し、CG-I 時の小文字ページ解除と整合

### Added
- `tests/regression` に `$05` トグル・`$06` 無視・色ビット保持・QD スワップ文言（ひらがな／カタカナ混在）のクリーンルーム回帰テスト（22 項目）を追加

## [0.4.3-beta] - 2026-12-10

### Changed
- **モニタサブルーチン仕様を純正マニュアル（`1Z-009B` / `9Z-502M`）準拠に整備**:
  - `IPL.ROM` `$0003` (`GETL`) を純正仕様（`AF` 含む全レジスタ保存、最大 80 文字、`SHIFT+BREAK` 時にバッファ先頭へ `$1B, $0D` 格納）へ統一し、`IPLMOM` も追従
  - `EXT.ROM` の `ReadLine` および `*QF` の `Y/N` 待ち（`$0058` → 共通 `$001B GETKY`）を純正サブルーチン契約準拠に整理（結果として純正 `IPL.ROM`（`1Z-009B` / `1Z-009A`）と Open `EXT.ROM` の組み合わせでもモニタコマンドが動作するようになっています）

### Added
- `IPL.ROM` にマニュアル公開サブルーチン `ASC` (`$03DA`) / `HEX` (`$03F9`) / `HLHEX` (`$0410`) / `2HEX` (`$041F`) / `?PONT` (`$0FB1`) を追加
- `IPL.ROM` `$0030` (`MUSIC` / `MELDY`) で従来の `$0D`・`$C8` に加えてマニュアル記載の `$CB` 終端にも対応
- `tests/regression` に上記 5 エントリ・`GETL` 純正仕様・`MUSIC $CB` のクリーンルーム回帰テスト（54 項目）を追加

## [0.4.2-beta] - 2026-12-08

### Fixed
- `IPL.ROM` `$0027` (`LOAD1`) を `$10F0` 固定 128B 読込、`$002A` (`LOAD2`) をワーク `($1102)` サイズ・`($1104)` 読込先参照（純正 `1Z-009B` 契約）に統一し、`EXT.ROM` のステージング処理も追従
- `RdSyncInfo`（ヘッダ `'1'`×30 以上）と `RdSyncData`（データ `'1'`×15〜29＋`'0'`×12 以上）を分離し、`$0027` を挟まず直接 `$002A` を呼ぶ多段 CMT ロードで後続ヘッダを読み飛ばせるように修正
- `CmtMotorOff` の立上がりエッジ待機ウェイトを短縮し、テープ終端付近でのモータ停止時にリモート状態が再反転する問題を解消

### Added
- `tests/regression` に直接 `$002A` 多段ロードのクリーンルーム回帰テストを追加

## [0.4.1-beta] - 2026-12-07

### Changed
- 用途やソフトウェアによって純正モニタとの非互換・未対応が残る現状を明示するため、バージョン表記をベータ版（`0.4.1-beta`）へ移行し、`README.md` / `docs/COMPATIBILITY.md` に注意書きを追記
- モニタ機能（`[M]`）の UI・操作性を純正（`9Z-502M`）準拠に刷新：突入時の画面クリア＆1行タイトル表示、白/青 `$71`・スペース無しの `*` プロンプト、`IPL.ROM` の `GETL`/`GETKY`/`PRNT`/`INKEY$` 統合による点滅カーソル・デバウンス・小文字コマンド対応、`*D` 20行（`$A0`B）スペース区切り表示、`*M` の `Shift+BREAK` 終了、`*QD` / `*QF` / `*QS` / `*S` プロンプト・結果・エラー表示（`QD:Not ready` / `QD:Write protect` / `OK!`）を統一
- `IPL.ROM` のキー走査（`ScanAll` / `GETKY_CORE` / `BrkQuick` / `GL_WAIT`）で `SHIFT` 押下中の同一列内 `CTRL` / `BREAK (0x08)` スキャンおよび `Shift+BREAK (0x08)` による中断検出を修正
- ブートメニューの配色（青背景・白文字 `$71`）、小文字表記・`status :` 表示、メニュー選択起動時の画面クリアおよび `"IPL is loading "` 出力位置・書式を改善（自動ブート時はタイトル非表示）
- `IPL.ROM` のキー入力（`GETKY` デバウンス・文字コード、`BRKEY` 高速パス）、サウンド／タイマゲート（`MUSIC`/`TEMPO`/`MLDST`/`MLDSP`/`BEEP`/`DURTBL`）、表示（`PRNT_C`/`PRNT_E`/`PRNTT`）の互換性を改善
- `EXT.ROM` の `QDIO` ブロック読み飛ばし FIFO オーバーラン対策、QD ブート引き渡しレジスタ契約（`BC=$0300`, `DE=$10F1`, `A=0`）、および互換ピン留め（`$EEFB`, `$EF85 QdFindInfo`）を追加

### Added
- クリーンルーム回帰テストスイート（`tests/regression`）および `CMT SAVE1/SAVE2` PWM ラウンドトリップ検証を追加

## [0.4.0] - 2026-12-05

### Added
- `VERSION` ファイルおよび `build.ps1` からの起動バナー（`MSG_BANNER` 40 桁固定）自動埋め込み（`src/version.inc`）を導入
- サブモニタの CMT ロード＆実行コマンド `*L`（純正準拠）を実装
- [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md)（実装／未実装・意図的差異の一覧）を追加

### Changed
- CG フォント ROM（`FONT.ROM`）および Web フォントエディタを別リポジトリ [hiromsa/mz1500-open-font](https://github.com/hiromsa/mz1500-open-font) へ分離し、本リポジトリをモニタ ROM（`IPL.ROM` + `EXT.ROM`）専用構成へ整理
- サブモニタの CMT ロードコマンドを `*L` に一本化（旧 `*C` エイリアスを削除）
- ビルド手順を `build.ps1` に一本化
- 自動ブート（`MZ-1E05` 非接続時の純正挙動含む）のドキュメント説明を実機仕様に合わせて修正

## [0.3.0] - 2026-12-04

### Added
- `IPL.ROM` (`$0000–$0FFF`)・`EXT.ROM` (`$E800–$FFFF`) 公開／互換固定エントリ実装（`5Z001 BASIC`・主要市販タイトル動作確認）
- Quick Disk IOCS (`$FA00`: コマンド `01–06`)、FD ブート、`MZ-1R12` CMOS RAM 対応（`*EB` / `*ES`）、CMT `*S` / `*V` の `$D000+` 対応
