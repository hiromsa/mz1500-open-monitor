# Changelog

本プロジェクトは [Semantic Versioning](https://semver.org/) に準拠してバージョン管理します。

## [Unreleased]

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
