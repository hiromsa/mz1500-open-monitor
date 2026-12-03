#!/bin/bash
# Phase 3 regression: BOTH monitor ROMs self-made (IPL = phase 3,
# EXT = phase 1), FONT.ROM genuine. Runs the phase 1 regression set
# against the headless CLI of the FD-capable main worktree.
# Screenshots (PPM -> PNG) and text dumps land in shots/.
set -e
cd "$(dirname "$0")"

EMU_MAIN=~/workspace/mz1500_emulator_main
CLI_DLL="$EMU_MAIN/src/Mz1500.Cli/bin/Release/net9.0-windows/Mz1500.Cli.dll"
SRC_ROMS=~/workspace/mz1500/roms

if [ ! -f "$CLI_DLL" ]; then
    echo "CLI not built: $CLI_DLL"
    exit 1
fi

TEST_ROMS=/tmp/mz1500-phase3-roms
mkdir -p "$TEST_ROMS"
cp "$SRC_ROMS/FONT.ROM" "$TEST_ROMS/"
cp ../phase1/EXT.ROM "$TEST_ROMS/"
cp IPL.ROM "$TEST_ROMS/"

export TMPDIR=~/tmp-dotnet
export DOTNET_CLI_TELEMETRY_OPTOUT=1
mkdir -p shots

run() {  # name frames extra-args...
    local name="$1"; local frames="$2"; shift 2
    ~/dotnet/dotnet "$CLI_DLL" --roms "$TEST_ROMS" --frames "$frames" \
        --ppm "shots/${name}.ppm" "$@" > "shots/${name}.txt" 2>&1
    python3 -c "from PIL import Image; Image.open('shots/${name}.ppm').save('shots/${name}.png')"
    rm "shots/${name}.ppm"
    echo "== $name done"
}

# 1. No QD: EXT menu must appear (IPL cold start -> EXT START0)
run noqd 400

# 2. mzbasic.qdf auto-boot -> BASIC READY, then PRINT 123
run mzbasic 1500 --qd ~/workspace/user/files/mzbasic.qdf \
    --key P@950 --key R@980 --key I@1010 --key N@1040 --key T@1070 \
    --key " "@1100 --key 1@1130 --key 2@1160 --key 3@1190 --key $'\r'@1230

# 3. HOSHI.mzt via QD: title screen
run hoshi 900 --qd ~/workspace/your_files/HOSHI.mzt

# 4. $0000-load special rule (synthetic image from phase 1 work)
if [ -f /tmp/mztest/zerotest.mzt ]; then
    run zerotest 600 --qd /tmp/mztest/zerotest.mzt
fi

echo "ALL DONE"
