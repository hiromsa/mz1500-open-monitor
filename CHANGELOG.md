# Changelog

本プロジェクトは [Semantic Versioning](https://semver.org/) に準拠してバージョン管理します。

## [Unreleased]

## [0.4.1-beta] - 2026-12-07

### Changed
- 用途やソフトウェアによって純正モニタとの非互換・未対応が残る現状を明示するため、バージョン表記をベータ版（`0.4.1-beta`）へ移行し、`README.md` / `docs/COMPATIBILITY.md` に注意書きを追記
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
