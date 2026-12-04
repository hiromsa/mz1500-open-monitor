$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $RepoRoot

$Sjasmplus = $env:SJASMPLUS
if (-not $Sjasmplus) {
    $cmd = Get-Command sjasmplus -ErrorAction SilentlyContinue
    if ($cmd) {
        $Sjasmplus = $cmd.Source
    } elseif (Test-Path "C:\tools\bin\sjasmplus-1.24.0.win\sjasmplus.exe") {
        $Sjasmplus = "C:\tools\bin\sjasmplus-1.24.0.win\sjasmplus.exe"
    } else {
        throw "sjasmplus not found. Put sjasmplus in PATH or set `$env:SJASMPLUS."
    }
}

if (Get-Command py -ErrorAction SilentlyContinue) {
    function Invoke-Python([string[]]$ScriptArgs) {
        & py -3 @ScriptArgs
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
} elseif (Get-Command python3 -ErrorAction SilentlyContinue) {
    function Invoke-Python([string[]]$ScriptArgs) {
        & python3 @ScriptArgs
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
} elseif (Get-Command python -ErrorAction SilentlyContinue) {
    function Invoke-Python([string[]]$ScriptArgs) {
        & python @ScriptArgs
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
} else {
    throw "python not found."
}

New-Item -ItemType Directory -Force -Path "roms" | Out-Null

& $Sjasmplus --raw="roms/IPL.ROM" "src/monitor_ipl.asm"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $Sjasmplus --raw="roms/EXT.ROM" "src/monitor_ext.asm"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Invoke-Python @("src/gen_font.py")

Invoke-Python @("-c", @"
ipl = open('roms/IPL.ROM', 'rb').read()
assert len(ipl) == 4096, f'IPL.ROM size mismatch: {len(ipl)}'
for a in [0x0000,0x0003,0x0006,0x0009,0x000C,0x000F,0x0012,0x0015,0x0018,0x001B,0x001E,0x0021,0x0024,0x0027,0x002A,0x002D,0x0030,0x0033,0x0038,0x003B,0x003E,0x0041,0x0047,0x0058,0x00E8,0x00EE,0x011B,0x0143,0x014A,0x015E,0x0164,0x02AE,0x0BB9,0x0BCE]:
    assert ipl[a] == 0xC3, f'IPL {a:04X}: {ipl[a]:02X}'
for a, op in {0x0108:0xE3,0x012D:0x5E,0x0132:0x5E,0x0137:0xAF,0x0138:0x77,0x013D:0xAF,0x013E:0x12,0x0151:0x7E,0x0158:0x85,0x02BE:0x3E,0x0946:0xD5,0x0DA6:0xC5,0x0DDC:0xC5}.items():
    assert ipl[a] == op, f'IPL {a:04X}: {ipl[a]:02X} != {op:02X}'
ext = open('roms/EXT.ROM', 'rb').read()
assert len(ext) == 6144 and ext[0] == 0x00
for off in [0x0001,0x0004,0x0007,0x000A,0x000D]:
    assert ext[off] == 0xC3
assert ext[0x000E] == 0x00 and ext[0x000F] == 0xFA
for a, op in {0xEA0E:0xC3,0xEF1D:0xC3,0xEF7A:0xB7,0xEFB5:0x3E,0xF2BB:0x32,0xF318:0x3E}.items():
    assert ext[a - 0xE800] == op
font = open('roms/FONT.ROM', 'rb').read()
assert len(font) == 4096
print('Build & verify OK: IPL.ROM (4096B), EXT.ROM (6144B), FONT.ROM (4096B)')
"@)
