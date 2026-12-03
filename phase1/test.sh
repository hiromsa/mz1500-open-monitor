#!/bin/bash
# Phase 1 のテスト: 自分のエミュレータで EXT.ROM を差し替えて起動
# 使い方:
#   ./test.sh                  … QDなしで起動 (バナーとメニューが出るか)
#   ./test.sh /path/to/x.qdf   … QDを挿して自動ブートを試す (.mzt も可)
#   FRAMES=900 ./test.sh …     … 実行フレーム数を変更 (既定 400)
#
# エミュレータは FD 対応済み main ブランチのワークツリー
# (~/workspace/mz1500_emulator_main、コミット da31d7e 相当) の
# ビルド済み CLI を使う。IPL.ROM / FONT.ROM は純正 ROM 置き場
# (~/workspace/mz1500/roms/) から借り、EXT.ROM だけ自作版に差し替える。
set -e
cd "$(dirname "$0")"

EMU_MAIN=~/workspace/mz1500_emulator_main
CLI_DLL="$EMU_MAIN/src/Mz1500.Cli/bin/Release/net9.0-windows/Mz1500.Cli.dll"
SRC_ROMS=~/workspace/mz1500/roms
FRAMES="${FRAMES:-400}"

if [ ! -f "$CLI_DLL" ]; then
    echo "CLI が未ビルドです: $CLI_DLL"
    echo "先に: (cd $EMU_MAIN && TMPDIR=~/tmp-dotnet ~/dotnet/dotnet build src/Mz1500.Cli -c Release)"
    exit 1
fi

TEST_ROMS=/tmp/mz1500-test-roms
mkdir -p "$TEST_ROMS"
cp "$SRC_ROMS/IPL.ROM" "$SRC_ROMS/FONT.ROM" "$TEST_ROMS/"
cp EXT.ROM "$TEST_ROMS/"

export TMPDIR=~/tmp-dotnet
export DOTNET_CLI_TELEMETRY_OPTOUT=1

QD_ARG=()
if [ -n "$1" ]; then
    QD_ARG=(--qd "$1")
fi

~/dotnet/dotnet "$CLI_DLL" \
    --roms "$TEST_ROMS" --frames "$FRAMES" "${QD_ARG[@]}"
