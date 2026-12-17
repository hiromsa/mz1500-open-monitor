using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using Mz1500.Core.Machine;
using Mz1500.Core.Storage;

var repoRoot = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "..", ".."));
var romDir = args.Length > 0 ? args[0] : Path.Combine(repoRoot, "roms");
if (!File.Exists(Path.Combine(romDir, "IPL.ROM")) || !File.Exists(Path.Combine(romDir, "EXT.ROM")))
{
    Console.Error.WriteLine($"ROMs not found in: {romDir}");
    return 1;
}

int passed = 0;
int failed = 0;

void AssertTrue(bool cond, string name, string detail = "")
{
    if (cond)
    {
        passed++;
    }
    else
    {
        failed++;
        Console.Error.WriteLine($"[FAIL] {name}{(string.IsNullOrEmpty(detail) ? "" : ": " + detail)}");
    }
}

void AssertEqual<T>(T actual, T expected, string name) where T : IEquatable<T>
{
    if (EqualityComparer<T>.Default.Equals(actual, expected))
    {
        passed++;
    }
    else
    {
        failed++;
        Console.Error.WriteLine($"[FAIL] {name}: expected {expected}, got {actual}");
    }
}

Mz1500Machine BootToMenu()
{
    var m = new Mz1500Machine();
    m.LoadRoms(romDir);
    m.Reset();
    for (int f = 0; f < 220; f++) m.RunFrame();
    return m;
}

(bool ok, long tStates) RunSubroutine(
    Mz1500Machine m,
    ushort addr,
    byte a = 0, ushort bc = 0x1234, ushort de = 0x5678, ushort hl = 0x9ABC,
    bool startEI = true,
    int maxSteps = 500000)
{
    byte[] prog = [
        startEI ? (byte)0xFB : (byte)0xF3,
        0xDD, 0x21, 0x22, 0x11,             // LD IX, $1122
        0xFD, 0x21, 0x44, 0x33,             // LD IY, $3344
        0x01, (byte)bc, (byte)(bc >> 8),    // LD BC, bc
        0x11, (byte)de, (byte)(de >> 8),    // LD DE, de
        0x21, (byte)hl, (byte)(hl >> 8),    // LD HL, hl
        0x3E, a,                            // LD A, a
        0xCD, (byte)addr, (byte)(addr >> 8),// CALL addr
        0x76                                // HALT
    ];
    Array.Copy(prog, 0, m.Memory.Ram, 0x2000, prog.Length);
    m.Cpu.Registers.PC = 0x2000;
    m.Cpu.Registers.SP = unchecked((short)0x10F0);

    int callPc = 0x2000 + prog.Length - 4;
    int haltPc = 0x2000 + prog.Length - 1;
    long tStart = 0;
    bool measuring = false;

    for (int step = 0; step < maxSteps; step++)
    {
        if (!measuring && m.Cpu.Registers.PC == callPc)
        {
            measuring = true;
            tStart = m.Cpu.TStatesElapsed;
        }
        if (m.Cpu.Registers.PC == haltPc)
        {
            return (true, m.Cpu.TStatesElapsed - tStart);
        }
        m.StepInstruction();
    }
    return (false, -1);
}

Console.WriteLine($"Running clean-room regression suite against: {romDir}");

// 1. ROM binary & fixed-address contracts
{
    var ipl = File.ReadAllBytes(Path.Combine(romDir, "IPL.ROM"));
    var ext = File.ReadAllBytes(Path.Combine(romDir, "EXT.ROM"));
    AssertEqual(ipl.Length, 4096, "IPL.ROM size");
    AssertEqual(ext.Length, 6144, "EXT.ROM size");

    byte[] expectedDur = [1, 2, 3, 4, 6, 8, 12, 16, 24, 32];
    for (int i = 0; i < expectedDur.Length; i++)
        AssertEqual(ipl[0x029C + i], expectedDur[i], $"DURTBL[{i}] at $029C");
}

// 2. PRNTT ($000F) preserves BC, DE, HL and advances to 10-column stop
{
    var m = BootToMenu();
    m.Memory.Ram[0x1171] = 2;
    m.Memory.Ram[0x1172] = 0;
    var (ok, _) = RunSubroutine(m, 0x000F, bc: 0x1234, de: 0x5678, hl: 0x9ABC);
    AssertTrue(ok, "PRNTT completes");
    AssertEqual((ushort)m.Cpu.Registers.BC, (ushort)0x1234, "PRNTT preserves BC");
    AssertEqual((ushort)m.Cpu.Registers.DE, (ushort)0x5678, "PRNTT preserves DE");
    AssertEqual((ushort)m.Cpu.Registers.HL, (ushort)0x9ABC, "PRNTT preserves HL");
    AssertEqual(m.Memory.Ram[0x1171], (byte)10, "PRNTT advances cursor X to 10");
}

// 3. PRNT ($0012): 'A', $0D (returns A=$CD), $03 (printable), $16 (CLS)
{
    var m = BootToMenu();
    m.Memory.Ram[0x1171] = 5;
    m.Memory.Ram[0x1172] = 5;
    var (ok1, _) = RunSubroutine(m, 0x0012, a: (byte)'A');
    AssertTrue(ok1, "PRNT 'A' completes");
    AssertEqual(m.Cpu.Registers.A, (byte)'A', "PRNT 'A' preserves A");
    AssertEqual(m.Memory.Ram[0x1171], (byte)6, "PRNT 'A' advances X");

    var (ok2, _) = RunSubroutine(m, 0x0012, a: 0x0D);
    AssertTrue(ok2, "PRNT $0D completes");
    AssertEqual(m.Cpu.Registers.A, (byte)0xCD, "PRNT $0D returns A=$CD");
    AssertEqual(m.Memory.Ram[0x1171], (byte)0, "PRNT $0D resets X to 0");
    AssertEqual(m.Memory.Ram[0x1172], (byte)6, "PRNT $0D increments Y");

    m.Memory.Ram[0x1171] = 5;
    m.Memory.Ram[0x1172] = 5;
    var (ok3, _) = RunSubroutine(m, 0x0012, a: 0x03);
    AssertTrue(ok3, "PRNT $03 completes");
    AssertEqual(m.Memory.Ram[0x1171], (byte)6, "PRNT $03 renders printable char");

    var (ok4, _) = RunSubroutine(m, 0x0012, a: 0x16);
    AssertTrue(ok4, "PRNT $16 (CLS) completes");
    AssertEqual(m.Memory.Ram[0x1171], (byte)0, "PRNT $16 resets X");
    AssertEqual(m.Memory.Ram[0x1172], (byte)0, "PRNT $16 resets Y");
}

// 4. PRNT_C ($0946): $60..$68 map to $C0..$C8 in display code, must NOT trigger CTRL_D; writes display code to VRAM
{
    var m = BootToMenu();
    m.Memory.Ram[0x1171] = 0;
    m.Memory.Ram[0x1172] = 5;
    var (okL, _) = RunSubroutine(m, 0x0946, bc: (byte)'L', de: 0x5678, hl: 0x9ABC);
    AssertTrue(okL, "PRNT_C 'L' completes");
    AssertEqual(m.Memory.Vram[5 * 40 + 0], (byte)0x0C, "PRNT_C 'L' writes display code $0C (not $4C)");
    AssertEqual(m.Cpu.Registers.C, (byte)0x0C, "PRNT_C 'L' returns display code in C");

    for (byte ch = 0x60; ch <= 0x68; ch++)
    {
        m.Memory.Ram[0x1171] = 5;
        m.Memory.Ram[0x1172] = 5;
        var (ok, _) = RunSubroutine(m, 0x0946, bc: ch, de: 0x5678, hl: 0x9ABC);
        AssertTrue(ok, $"PRNT_C ${ch:X2} completes");
        AssertEqual(m.Memory.Ram[0x1171], (byte)6, $"PRNT_C ${ch:X2} advances X (not CTRL_D)");
        AssertEqual(m.Memory.Ram[0x1172], (byte)5, $"PRNT_C ${ch:X2} keeps Y");
        AssertEqual((ushort)m.Cpu.Registers.DE, (ushort)0x5678, $"PRNT_C ${ch:X2} preserves DE");
        AssertEqual((ushort)m.Cpu.Registers.HL, (ushort)0x9ABC, $"PRNT_C ${ch:X2} preserves HL");
    }
}

// 5. BRKEY ($001E): fast execution (<600T) and accurate Shift+Break detection
{
    var m = BootToMenu();
    var (ok1, t1) = RunSubroutine(m, 0x001E);
    AssertTrue(ok1, "BRKEY (none) completes");
    AssertTrue(t1 > 0 && t1 < 600, "BRKEY (none) fast", $"T={t1}");
    AssertTrue((m.Cpu.Registers.F & 0x40) == 0, "BRKEY (none) ZF=0");

    m.Keyboard.SetKey(0x10, true); // SHIFT (col 8 bit 0)
    m.Keyboard.SetKey(0x70, true); // BREAK/F1 (col 9 bit 7)
    var (ok2, t2) = RunSubroutine(m, 0x001E);
    AssertTrue(ok2, "BRKEY (Shift+F1/Break) completes");
    AssertTrue(t2 > 0 && t2 < 600, "BRKEY (Shift+F1/Break) fast", $"T={t2}");
    AssertTrue((m.Cpu.Registers.F & 0x40) != 0, "BRKEY (Shift+F1/Break) ZF=1");

    m.Keyboard.Reset();
    m.Keyboard.SetKey(0x10, true); // SHIFT (col 8 bit 0)
    m.Keyboard.SetKey(0x08, true); // BREAK (col 8 bit 7)
    var (ok3, t3) = RunSubroutine(m, 0x001E);
    AssertTrue(ok3, "BRKEY (Shift+0x08 Break) completes");
    AssertTrue(t3 > 0 && t3 < 600, "BRKEY (Shift+0x08 Break) fast", $"T={t3}");
    AssertTrue((m.Cpu.Registers.F & 0x40) != 0, "BRKEY (Shift+0x08 Break) ZF=1");
}

// 6. MUSIC ($0030) + TEMPO ($0041) timing & gate behavior
{
    var m = BootToMenu();
    byte[] mml = Encoding.ASCII.GetBytes("O4C1D1R1E1\r");
    Array.Copy(mml, 0, m.Memory.Ram, 0x3000, mml.Length);
    byte[] prog = [0x3E, 0x04, 0xCD, 0x41, 0x00, 0x11, 0x00, 0x30, 0xCD, 0x30, 0x00, 0x76];
    Array.Copy(prog, 0, m.Memory.Ram, 0x2000, prog.Length);
    m.Cpu.Registers.PC = 0x2000;
    m.Cpu.Registers.SP = unchecked((short)0x10F0);
    long t0 = m.Cpu.TStatesElapsed;
    bool done = false;
    for (int i = 0; i < 4000000; i++)
    {
        if (m.Cpu.Registers.PC == 0x200B) { done = true; break; }
        m.StepInstruction();
    }
    long elapsed = m.Cpu.TStatesElapsed - t0;
    AssertTrue(done, "MUSIC MML completes");
    AssertTrue(elapsed > 1_000_000 && elapsed < 80_000_000, "MUSIC MML duration in expected range", $"T={elapsed}");
}

// 7. WAIT_VBLK ($0DA6) & ?ADCN/$0BB9 <-> ?DACN/$0BCE
{
    var m = BootToMenu();
    var (okV, tV) = RunSubroutine(m, 0x0DA6);
    AssertTrue(okV, "WAIT_VBLK completes");
    AssertTrue(tV > 0 && tV < 120000, "WAIT_VBLK completes within ~1-2 frames", $"T={tV}");

    var (okA, _) = RunSubroutine(m, 0x0BB9, a: (byte)'M');
    AssertTrue(okA, "?ADCN completes");
    AssertEqual(m.Cpu.Registers.A, (byte)0x0D, "?ADCN('M') == $0D");

    var (okD, _) = RunSubroutine(m, 0x0BCE, a: 0x0D);
    AssertTrue(okD, "?DACN completes");
    AssertEqual(m.Cpu.Registers.A, (byte)'M', "?DACN($0D) == 'M'");
}

// 8. QD IOCS ($FA00): Ready/Protect, Format, Write -> Read round-trip, QDPE limit, IFF1 preserve
{
    // 8a. No disk -> $32
    {
        var m = BootToMenu();
        m.Memory.Ram[0x1130] = 1; // cmd01
        var (ok, _) = RunSubroutine(m, 0xFA00, startEI: true);
        AssertTrue(ok, "QDIO cmd01 no-disk completes");
        AssertTrue((m.Cpu.Registers.F & 1) != 0, "QDIO cmd01 no-disk CF=1");
        AssertEqual(m.Cpu.Registers.A, (byte)0x32, "QDIO cmd01 no-disk error=$32");
        AssertTrue(m.Cpu.Registers.IFF1, "QDIO cmd01 preserves IFF1=1");
    }

    // 8b. Write-protected format -> $2E
    {
        var m = BootToMenu();
        m.QuickDisk.OpenDisk(QuickDiskImage.CreateBlankQdfBytes(true), false);
        m.QuickDisk.SetProtected(true);
        for (int f = 0; f < 5; f++) m.RunFrame();
        m.Memory.Ram[0x1130] = 2; // cmd02 Format
        var (ok, _) = RunSubroutine(m, 0xFA00, startEI: true);
        AssertTrue(ok, "QDIO cmd02 protected completes");
        AssertTrue((m.Cpu.Registers.F & 1) != 0, "QDIO cmd02 protected CF=1");
        AssertEqual(m.Cpu.Registers.A, (byte)0x2E, "QDIO cmd02 protected error=$2E");
    }

    // 8c. Format -> Write (cmd04) -> Read (cmd03) with QDPE limit check
    {
        var m = BootToMenu();
        m.QuickDisk.OpenDisk(QuickDiskImage.CreateBlankQdfBytes(true), false);
        for (int f = 0; f < 5; f++) m.RunFrame();

        m.Memory.Ram[0x1130] = 2; // Format
        var (okFmt, _) = RunSubroutine(m, 0xFA00, startEI: true);
        AssertTrue(okFmt && (m.Cpu.Registers.F & 1) == 0, "QDIO cmd02 format succeeds");

        // Prepare IBUFE ($10F0..$112F) for OBJ write (cmd04, pb=4: info+data)
        Array.Clear(m.Memory.Ram, 0x10F0, 64);
        m.Memory.Ram[0x10F0] = 0x01; // OBJ
        Encoding.ASCII.GetBytes("TESTFILE\r").CopyTo(m.Memory.Ram, 0x10F1);
        m.Memory.Ram[0x1104] = 0x20; m.Memory.Ram[0x1105] = 0x00; // size=32 (+$14)
        m.Memory.Ram[0x1106] = 0x00; m.Memory.Ram[0x1107] = 0x30; // load=$3000 (+$16)
        m.Memory.Ram[0x1108] = 0x00; m.Memory.Ram[0x1109] = 0x30; // exec=$3000 (+$18)

        byte[] payload = Enumerable.Range(0, 32).Select(i => (byte)(i ^ 0xA5)).ToArray();
        Array.Copy(payload, 0, m.Memory.Ram, 0x3000, payload.Length);

        m.Memory.Ram[0x1130] = 4; // Write
        m.Memory.Ram[0x1131] = 4; // info + data
        m.Memory.Ram[0x1132] = 0xF0; m.Memory.Ram[0x1133] = 0x10; // QDPC=IBUFE ($10F0)
        m.Memory.Ram[0x1136] = 0x00; m.Memory.Ram[0x1137] = 0x30; // QDPG=$3000
        m.Memory.Ram[0x1138] = 0x20; m.Memory.Ram[0x1139] = 0x00; // QDPI=32
        var (okWr, _) = RunSubroutine(m, 0xFA00, startEI: true);
        AssertTrue(okWr && (m.Cpu.Registers.F & 1) == 0, "QDIO cmd04 write succeeds");

        // Clear HDPT via cmd05, then read back into $3200 with QDPE=16 (truncation guard)
        m.Memory.Ram[0x1130] = 5;
        var (okClr, _) = RunSubroutine(m, 0xFA00, startEI: true);
        AssertTrue(okClr && (m.Cpu.Registers.F & 1) == 0, "QDIO cmd05 HDPT clear succeeds");

        Array.Fill(m.Memory.Ram, (byte)0xCC, 0x3200, 32);
        m.Memory.Ram[0x1130] = 3; // Read
        m.Memory.Ram[0x1131] = 1; // data
        m.Memory.Ram[0x1132] = 0x00; m.Memory.Ram[0x1133] = 0x32; // QDPC=$3200
        m.Memory.Ram[0x1134] = 16;   m.Memory.Ram[0x1135] = 0x00; // QDPE=16
        var (okRd, _) = RunSubroutine(m, 0xFA00, startEI: true);
        AssertTrue(okRd && (m.Cpu.Registers.F & 1) == 0, "QDIO cmd03 read with QDPE=16 succeeds");
        for (int i = 0; i < 16; i++)
            AssertEqual(m.Memory.Ram[0x3200 + i], payload[i], $"QDIO read[{i}] within QDPE");
        AssertEqual(m.Memory.Ram[0x3210], (byte)0xCC, "QDIO read does not overrun QDPE boundary");
    }
}

// 9. Monitor menu -> 'M' key clears screen, prints monitor banner, and shows '*' prompt at row 1 col 0
{
    var m = BootToMenu();
    m.Keyboard.SetKey('M', true);
    for (int f = 0; f < 6; f++) m.RunFrame();
    m.Keyboard.SetKey('M', false);
    for (int f = 0; f < 10; f++) m.RunFrame();

    AssertEqual(m.Memory.Vram[0], (byte)0x6B, "Monitor banner row 0 starts with '*'");
    AssertEqual(m.Memory.Vram[4], (byte)0x0F, "Monitor banner has 'O' (OPEN MONITOR)");
    AssertEqual(m.Memory.Vram[40], (byte)0x6B, "Monitor prompt '*' at row 1 col 0");
    AssertEqual(m.Memory.Vram[0x800 + 40], (byte)0x71, "Monitor prompt '*' attr $71 (blue/white)");
    AssertEqual(m.Memory.Vram[41], (byte)0x00, "Monitor prompt has no trailing space");
}

// 10. Boot menu initial hardware/work contract + blue/white ($71) lowercase layout
{
    var m = BootToMenu();
    AssertEqual(m.Memory.Ram[0x1038], (byte)0xC3, "INT38H vector JP at $1038");
    AssertEqual(m.Memory.Ram[0x119E], (byte)0x04, "Default TEMPO at $119E");
    AssertEqual(m.Memory.Ram[0x11A1], (byte)0xF8, "Default BEEP div lo at $11A1");
    AssertEqual(m.Memory.Ram[0x11A2], (byte)0x03, "Default BEEP div hi at $11A2");
    AssertEqual(m.Memory.Vram[1], (byte)0x0D, "Boot menu 'm' display code $0D");
    AssertEqual(m.Memory.Vram[0x800 + 1], (byte)0xF1, "Boot menu lowercase 'm' attr $F1 ($71|$80)");
    AssertEqual(m.Memory.Vram[0x800 + 3], (byte)0x71, "Boot menu '-' attr $71 (blue/white)");
}

// 11. CR1 ($0006), CR2 ($0009), PRNTS ($000C), MSG ($0015), RST 18H ($0018)
{
    var m = BootToMenu();
    m.Memory.Ram[0x1171] = 0;
    m.Memory.Ram[0x1172] = 0;
    RunSubroutine(m, 0x0009); // CR2 at col 0 -> no newline
    AssertEqual(m.Memory.Ram[0x1172], (byte)0, "CR2 at col 0 does not newline");

    RunSubroutine(m, 0x000C); // PRNTS -> col 1
    AssertEqual(m.Memory.Ram[0x1171], (byte)1, "PRNTS advances X to 1");

    RunSubroutine(m, 0x0009); // CR2 at col 1 -> newline
    AssertEqual(m.Memory.Ram[0x1171], (byte)0, "CR2 at col 1 resets X to 0");
    AssertEqual(m.Memory.Ram[0x1172], (byte)1, "CR2 at col 1 increments Y to 1");

    RunSubroutine(m, 0x0006); // CR1 -> Y=2
    AssertEqual(m.Memory.Ram[0x1172], (byte)2, "CR1 increments Y to 2");

    Encoding.ASCII.GetBytes("HI\r").CopyTo(m.Memory.Ram, 0x3100);
    var (okMsg, _) = RunSubroutine(m, 0x0015, de: 0x3100);
    AssertTrue(okMsg, "MSG completes");
    AssertEqual(m.Memory.Ram[0x1171], (byte)2, "MSG prints 'HI' advancing X to 2");

    m.Memory.Ram[0x1171] = 0;
    var (okRst, _) = RunSubroutine(m, 0x0018, de: 0x3100);
    AssertTrue(okRst, "RST 18H completes");
    AssertEqual(m.Memory.Ram[0x1171], (byte)2, "RST 18H prints 'HI' advancing X to 2");
}

// 12. INKEY$ ($0058 mode 0/1) & FLGET ($09B3)
{
    var m = BootToMenu();
    var (okNone, _) = RunSubroutine(m, 0x0058, a: 0);
    AssertTrue(okNone, "INKEY$ mode 0 (none) completes");
    AssertEqual(m.Cpu.Registers.A, (byte)0, "INKEY$ mode 0 (none) returns 0");
    AssertTrue((m.Cpu.Registers.F & 0x40) != 0, "INKEY$ mode 0 (none) ZF=1");

    m.Keyboard.SetKey('Z', true);
    var (okZ, _) = RunSubroutine(m, 0x0058, a: 1);
    AssertTrue(okZ, "INKEY$ mode 1 ('Z') completes");
    AssertEqual(m.Cpu.Registers.A, (byte)'Z', "INKEY$ mode 1 returns 'Z'");

    m.Keyboard.Reset();
    m.Keyboard.SetKey('A', true);
    var (okFl, _) = RunSubroutine(m, 0x09B3, bc: 0x1234, de: 0x5678, hl: 0x9ABC);
    AssertTrue(okFl, "FLGET ('A') completes");
    AssertEqual(m.Cpu.Registers.A, (byte)0x01, "FLGET ('A') returns display code $01");
    AssertEqual((ushort)m.Cpu.Registers.BC, (ushort)0x1234, "FLGET preserves BC");
    AssertEqual((ushort)m.Cpu.Registers.DE, (ushort)0x5678, "FLGET preserves DE");
    AssertEqual((ushort)m.Cpu.Registers.HL, (ushort)0x9ABC, "FLGET preserves HL");
}

// 13. CMT SAVE1/SAVE2 ($0021/$0024) PWM waveform capture & decode round-trip
{
    var m = BootToMenu();
    byte[] payload = Enumerable.Range(0, 64).Select(i => (byte)(i * 3 + 7)).ToArray();
    Array.Clear(m.Memory.Ram, 0x10F0, 128);
    m.Memory.Ram[0x10F0] = 0x01;
    Encoding.ASCII.GetBytes("REGTEST\r").CopyTo(m.Memory.Ram, 0x10F1);
    m.Memory.Ram[0x1102] = 64; m.Memory.Ram[0x1103] = 0;
    m.Memory.Ram[0x1104] = 0x00; m.Memory.Ram[0x1105] = 0x30;
    m.Memory.Ram[0x1106] = 0x00; m.Memory.Ram[0x1107] = 0x30;
    Array.Copy(payload, 0, m.Memory.Ram, 0x3000, payload.Length);

    var trans = new List<(long t, int lvl)>();
    int last = -1;
    m.Ppi.PortCWritten += v => { int l = (v >> 1) & 1; if (l != last) { trans.Add((m.Cpu.TStatesElapsed, l)); last = l; } };

    byte[] prog = [
        0x21, 0xF0, 0x10, 0x01, 0x80, 0x00, 0xCD, 0x21, 0x00, // SAVE1
        0x21, 0x00, 0x30, 0x01, 0x40, 0x00, 0xCD, 0x24, 0x00, // SAVE2
        0x76
    ];
    Array.Copy(prog, 0, m.Memory.Ram, 0x2000, prog.Length);
    m.Cpu.Registers.PC = 0x2000;
    m.Cpu.Registers.SP = unchecked((short)0x10F0);
    bool done = false;
    for (int i = 0; i < 25_000_000; i++)
    {
        if (m.Cpu.Registers.PC == 0x2000 + prog.Length - 1) { done = true; break; }
        m.StepInstruction();
    }
    AssertTrue(done, "CMT SAVE1+SAVE2 completes");

    var bits = new List<int>();
    for (int i = 0; i + 1 < trans.Count; i++)
        if (trans[i].lvl == 1) bits.Add((trans[i + 1].t - trans[i].t) > 1300 ? 1 : 0);

    int pos = 0;
    int NextBit() => pos < bits.Count ? bits[pos++] : -1;
    int ReadByte()
    {
        int b; do { b = NextBit(); if (b < 0) return -1; } while (b == 0);
        int v = 0;
        for (int k = 0; k < 8; k++) { int bit = NextBit(); if (bit < 0) return -1; v = (v << 1) | bit; }
        return v;
    }
    void Sync()
    {
        int ones = 0, b;
        while (true) { b = NextBit(); if (b < 0) throw new Exception("syncA"); if (b == 0) { ones = 0; continue; } if (++ones >= 8) break; }
        do { b = NextBit(); if (b < 0) throw new Exception("syncW"); } while (b == 1);
        do { b = NextBit(); if (b < 0) throw new Exception("syncB"); } while (b == 0);
    }
    byte[] ReadBlock(int len, out int calcSum, out int recvSum)
    {
        var d = new byte[len];
        calcSum = 0;
        for (int j = 0; j < len; j++)
        {
            d[j] = (byte)ReadByte();
            for (int k = 0; k < 8; k++) calcSum += (d[j] >> k) & 1;
        }
        recvSum = (ReadByte() << 8) | ReadByte();
        return d;
    }

    Sync();
    var inf1 = ReadBlock(128, out int infSum1, out int infRecv1);
    int b2; do { b2 = NextBit(); } while (b2 == 1); pos--;
    var inf2 = ReadBlock(128, out int infSum2, out int infRecv2);
    Sync();
    var dat = ReadBlock(64, out int datSum, out int datRecv);

    AssertEqual(infRecv1, infSum1, "CMT SAVE1 copy1 checksum");
    AssertEqual(infRecv2, infSum2, "CMT SAVE1 copy2 checksum");
    AssertTrue(inf1.SequenceEqual(inf2), "CMT SAVE1 two copies identical");
    AssertEqual(datRecv, datSum, "CMT SAVE2 data checksum");
    AssertTrue(dat.SequenceEqual(payload), "CMT SAVE2 payload round-trip matches");
}

// 14. $EF85 (QdFindInfo) wildcard ($0D) and filename match + QD boot handover (BC=$0300, DE=$10F1, A=0)
{
    var m = BootToMenu();
    m.QuickDisk.OpenDisk(QuickDiskImage.CreateBlankQdfBytes(true), false);
    for (int f = 0; f < 5; f++) m.RunFrame();

    // Format and write a tiny stub OBJ at $3400 that captures AF/BC/DE into $2200.. and HALTs.
    m.Memory.Ram[0x1130] = 2; // Format
    var (okFmt, _) = RunSubroutine(m, 0xFA00, startEI: true);
    AssertTrue(okFmt && (m.Cpu.Registers.F & 1) == 0, "QD format for handover test");

    byte[] stub = [
        0x22, 0x00, 0x22,       // LD ($2200), HL
        0xED, 0x43, 0x02, 0x22, // LD ($2202), BC
        0xED, 0x53, 0x04, 0x22, // LD ($2204), DE
        0x32, 0x06, 0x22,       // LD ($2206), A
        0x76                    // HALT
    ];
    Array.Copy(stub, 0, m.Memory.Ram, 0x3400, stub.Length);
    Array.Clear(m.Memory.Ram, 0x10F0, 64);
    m.Memory.Ram[0x10F0] = 0x01; // OBJ
    Encoding.ASCII.GetBytes("SAMPLEBOOT\r").CopyTo(m.Memory.Ram, 0x10F1);
    m.Memory.Ram[0x1104] = (byte)stub.Length; m.Memory.Ram[0x1105] = 0x00;
    m.Memory.Ram[0x1106] = 0x00; m.Memory.Ram[0x1107] = 0x34; // load=$3400
    m.Memory.Ram[0x1108] = 0x00; m.Memory.Ram[0x1109] = 0x34; // exec=$3400

    m.Memory.Ram[0x1130] = 4; m.Memory.Ram[0x1131] = 4;
    m.Memory.Ram[0x1132] = 0xF0; m.Memory.Ram[0x1133] = 0x10;
    m.Memory.Ram[0x1136] = 0x00; m.Memory.Ram[0x1137] = 0x34;
    m.Memory.Ram[0x1138] = (byte)stub.Length; m.Memory.Ram[0x1139] = 0x00;
    var (okWr, _) = RunSubroutine(m, 0xFA00, startEI: true);
    AssertTrue(okWr && (m.Cpu.Registers.F & 1) == 0, "QD write stub for handover test");

    // 14a. Test $EF85 with $11A3 = $0D (wildcard)
    m.Memory.Ram[0x1130] = 5; // HDPT clear
    RunSubroutine(m, 0xFA00, startEI: true);
    Array.Clear(m.Memory.Ram, 0x10F0, 64);
    m.Memory.Ram[0x11A3] = 0x0D;
    var (okFind1, _) = RunSubroutine(m, 0xEF85, startEI: true);
    AssertTrue(okFind1, "$EF85 wildcard completes");
    AssertTrue((m.Cpu.Registers.F & 1) == 0, "$EF85 wildcard CF=0");
    AssertEqual(m.Cpu.Registers.A, (byte)0x0D, "$EF85 wildcard returns A=$0D");
    AssertEqual(m.Memory.Ram[0x10F1], (byte)'S', "$EF85 populates IBUFE");

    // 14b. Test $EF85 with missing filename -> CF=1
    m.Memory.Ram[0x1130] = 5;
    RunSubroutine(m, 0xFA00, startEI: true);
    Encoding.ASCII.GetBytes("NOFILE\r").CopyTo(m.Memory.Ram, 0x11A3);
    var (okFind2, _) = RunSubroutine(m, 0xEF85, startEI: true);
    AssertTrue(okFind2, "$EF85 missing-file completes");
    AssertTrue((m.Cpu.Registers.F & 1) != 0, "$EF85 missing-file returns CF=1");

    // 14c. Test QdBoot ($EA0E) handover registers (BC=$0300, DE=$10F1, A=0)
    Array.Clear(m.Memory.Ram, 0x2200, 16);
    m.Cpu.Registers.PC = 0xEA0E;
    m.Cpu.Registers.SP = unchecked((short)0x10F0);
    bool halted = false;
    for (int i = 0; i < 4_000_000; i++)
    {
        if (m.Cpu.Registers.PC == 0x340E) { halted = true; break; }
        m.StepInstruction();
    }
    AssertTrue(halted, "QdBoot reaches loaded stub HALT");
    AssertEqual((ushort)(m.Memory.Ram[0x2202] | (m.Memory.Ram[0x2203] << 8)), (ushort)0x0300, "QdBoot handover BC=$0300");
    AssertEqual((ushort)(m.Memory.Ram[0x2204] | (m.Memory.Ram[0x2205] << 8)), (ushort)0x10F1, "QdBoot handover DE=$10F1");
    AssertEqual(m.Memory.Ram[0x2206], (byte)0x00, "QdBoot handover A=$00");
}

// 15. Monitor interactive commands (D 20-line space format, M BS+Shift+Break, QD list/Not ready)
{
    void SendKey(Mz1500Machine m, int vk, int hold = 4, int wait = 8)
    {
        m.Keyboard.SetKey(vk, true);
        for (int i = 0; i < hold; i++) m.RunFrame();
        m.Keyboard.SetKey(vk, false);
        for (int i = 0; i < wait; i++) m.RunFrame();
    }
    void SendStr(Mz1500Machine m, string text)
    {
        foreach (char ch in text) SendKey(m, ch == '\r' ? 0x0D : ch);
        for (int i = 0; i < 15; i++) m.RunFrame();
    }
    string ReadRow(Mz1500Machine m, int row)
    {
        var sb = new StringBuilder();
        for (int x = 0; x < 40; x++)
        {
            byte d = m.Memory.Vram[row * 40 + x];
            byte a = m.Memory.Vram[0x800 + row * 40 + x];
            if (d == 0) sb.Append(' ');
            else if (d is >= 1 and <= 26) sb.Append((a & 0x80) != 0 ? (char)('a' + d - 1) : (char)('A' + d - 1));
            else if (d is >= 0x20 and <= 0x29) sb.Append((char)('0' + d - 0x20));
            else sb.Append(d switch { 0x6B => '*', 0x4F => ':', 0x62 => '"', 0x61 => '!', 0x2A => '-', 0x2E => '.', _ => '.' });
        }
        return sb.ToString().TrimEnd();
    }

    // 15a. D1200 outputs 20 lines without colon and advances DMPPTR to $12A0
    var m = BootToMenu();
    SendKey(m, 'M');
    SendStr(m, "D1200\r");
    AssertTrue(ReadRow(m, 2).StartsWith("1200 "), "Monitor D1200 starts with space-delimited 1200");
    AssertTrue(ReadRow(m, 21).StartsWith("1298 "), "Monitor D1200 prints 20 lines ending at 1298");
    AssertEqual(ReadRow(m, 22), "*", "Monitor D1200 returns to '*' on row 22");
    ushort dmpPtr = (ushort)(m.Memory.Ram[0x11DE] | (m.Memory.Ram[0x11DF] << 8));
    AssertEqual(dmpPtr, (ushort)0x12A0, "Monitor D1200 advances DMPPTR by $A0");

    // 15b. M1220 edits via BS and exits via Shift+BREAK (0x10+0x08)
    m = BootToMenu();
    SendKey(m, 'M');
    SendStr(m, "M1220\r");
    AssertEqual(ReadRow(m, 2), "1220 00", "Monitor M1220 prints space-delimited prompt");
    SendKey(m, 'A');
    SendKey(m, 'B');
    SendKey(m, 0x08); // BS
    SendKey(m, 'F');
    SendKey(m, 0x0D);
    AssertEqual(m.Memory.Ram[0x1220], (byte)0xAF, "Monitor M1220 BS+hex writes $AF");
    m.Keyboard.SetKey(0x10, true);
    m.Keyboard.SetKey(0x08, true);
    for (int i = 0; i < 6; i++) m.RunFrame();
    m.Keyboard.SetKey(0x08, false);
    m.Keyboard.SetKey(0x10, false);
    for (int i = 0; i < 15; i++) m.RunFrame();
    AssertEqual(ReadRow(m, 4), "*", "Monitor M exits to '*' via Shift+BREAK (0x08)");

    // 15c. QD (no disk) prints QD:Not ready; QD (1 file via QS) prints Directory of QD: / OBJ / OK!
    m = BootToMenu();
    SendKey(m, 'M');
    SendStr(m, "QD\r");
    AssertEqual(ReadRow(m, 2), "QD:Not ready", "Monitor QD no-disk prints QD:Not ready");

    m = BootToMenu();
    SendKey(m, 'M');
    m.QuickDisk.OpenDisk(QuickDiskImage.CreateBlankQdfBytes(true), false);
    SendStr(m, "QF\r");
    SendKey(m, 'Y');
    for (int f = 0; f < 150; f++) m.RunFrame();
    SendStr(m, "QS\rDEMO\r1200\r121F\r1200\r");
    for (int f = 0; f < 150; f++) m.RunFrame();
    SendStr(m, "QD\r");
    for (int f = 0; f < 100; f++) m.RunFrame();
    bool sawDirHdr = false, sawDemoEntry = false, sawOk = false;
    for (int r = 0; r < 25; r++)
    {
        var line = ReadRow(m, r);
        if (line == "Directory of QD:") sawDirHdr = true;
        if (line == "    OBJ   \"DEMO\"") sawDemoEntry = true;
        if (line == "OK!") sawOk = true;
    }
    AssertTrue(sawDirHdr, "Monitor QD prints Directory of QD:");
    AssertTrue(sawDemoEntry, "Monitor QD prints official OBJ entry format");
    AssertTrue(sawOk, "Monitor QD prints OK!");
}

// 16. Multi-stage CMT boot via direct $002A (LOAD2): skips next file's 128B info header and reads ($1102)/($1104)
{
    static byte[] BuildMztEntry(string name, ushort load, ushort exec, byte[] body)
    {
        var entry = new byte[128 + body.Length];
        entry[0] = 0x01;
        var nameBytes = Encoding.ASCII.GetBytes(name);
        Array.Copy(nameBytes, 0, entry, 1, Math.Min(16, nameBytes.Length));
        entry[1 + Math.Min(16, nameBytes.Length)] = 0x0D;
        entry[0x12] = (byte)(body.Length & 0xFF);
        entry[0x13] = (byte)(body.Length >> 8);
        entry[0x14] = (byte)(load & 0xFF);
        entry[0x15] = (byte)(load >> 8);
        entry[0x16] = (byte)(exec & 0xFF);
        entry[0x17] = (byte)(exec >> 8);
        Array.Copy(body, 0, entry, 128, body.Length);
        return entry;
    }

    byte[] stage2Payload = Enumerable.Range(0, 64).Select(i => (byte)((i * 11 + 5) & 0xFF)).ToArray();
    // Stage 1 at $1200: sets ($1102)=stage2Payload.Length, ($1104)=$3000, puts garbage BC=$0003,
    // skips $0027, calls $002A directly, stores F in $2100, and HALTs.
    byte[] stage1 = [
        0x21, (byte)stage2Payload.Length, 0x00, // LD HL, size
        0x22, 0x02, 0x11,                       // LD ($1102), HL
        0x21, 0x00, 0x30,                       // LD HL, $3000
        0x22, 0x04, 0x11,                       // LD ($1104), HL
        0x01, 0x03, 0x00,                       // LD BC, $0003 (intentionally wrong size!)
        0xCD, 0x2A, 0x00,                       // CALL $002A (LOAD2 directly)
        0xF5, 0xE1,                             // PUSH AF / POP HL
        0x22, 0x00, 0x21,                       // LD ($2100), HL
        0x76                                    // HALT
    ];
    byte[] e0 = BuildMztEntry("STAGE1", 0x1200, 0x1200, stage1);
    byte[] e1 = BuildMztEntry("STAGE2", 0x3000, 0x1200, stage2Payload);
    byte[] multiMzt = [.. e0, .. e1];

    var m = BootToMenu();
    m.DataRecorder.OpenTape(multiMzt);
    m.Keyboard.SetKey('C', true);
    for (int f = 0; f < 10; f++) m.RunFrame();
    m.Keyboard.SetKey('C', false);
    for (int f = 0; f < 2500 && m.Cpu.Registers.PC != 0x1218; f++) m.RunFrame();

    AssertEqual(m.Cpu.Registers.PC, (ushort)0x1218, "Multi-stage direct $002A halts after stage 2 load");
    AssertTrue((m.Memory.Ram[0x2100] & 1) == 0, "Multi-stage direct $002A succeeds (CF=0)");
    bool match = stage2Payload.Select((b, idx) => m.Memory.Ram[0x3000 + idx] == b).All(x => x);
    AssertTrue(match, "Multi-stage direct $002A skips header and loads full ($1102) payload to ($1104)");
}

// 17. Manual utility contracts: ASC ($03DA), HEX ($03F9), HLHEX ($0410), 2HEX ($041F), ?PONT ($0FB1)
{
    var m = BootToMenu();
    // ASC ($03DA): low nibble -> ASCII hex, preserves BC/DE/HL/IX/IY
    var (okAsc0, _) = RunSubroutine(m, 0x03DA, a: 0x05, bc: 0x1234, de: 0x5678, hl: 0x9ABC);
    AssertTrue(okAsc0, "ASC 0x05 completes");
    AssertEqual((byte)m.Cpu.Registers.A, (byte)'5', "ASC(0x05) == '5'");
    AssertEqual((ushort)m.Cpu.Registers.BC, (ushort)0x1234, "ASC preserves BC");
    AssertEqual((ushort)m.Cpu.Registers.DE, (ushort)0x5678, "ASC preserves DE");
    AssertEqual((ushort)m.Cpu.Registers.HL, (ushort)0x9ABC, "ASC preserves HL");

    var (okAscF, _) = RunSubroutine(m, 0x03DA, a: 0xFA);
    AssertTrue(okAscF, "ASC 0xFA completes");
    AssertEqual((byte)m.Cpu.Registers.A, (byte)'A', "ASC(0xFA) == 'A'");

    // HEX ($03F9): ASCII hex -> value (CF=0), invalid -> CF=1, preserves BC/DE/HL
    var (okHex9, _) = RunSubroutine(m, 0x03F9, a: (byte)'9', bc: 0x1111, de: 0x2222, hl: 0x3333);
    AssertTrue(okHex9, "HEX '9' completes");
    AssertEqual((byte)m.Cpu.Registers.A, (byte)9, "HEX('9') == 9");
    AssertTrue((m.Cpu.Registers.F & 1) == 0, "HEX('9') CF=0");
    AssertEqual((ushort)m.Cpu.Registers.BC, (ushort)0x1111, "HEX preserves BC");
    AssertEqual((ushort)m.Cpu.Registers.DE, (ushort)0x2222, "HEX preserves DE");
    AssertEqual((ushort)m.Cpu.Registers.HL, (ushort)0x3333, "HEX preserves HL");

    var (okHexF, _) = RunSubroutine(m, 0x03F9, a: (byte)'F');
    AssertTrue(okHexF, "HEX 'F' completes");
    AssertEqual((byte)m.Cpu.Registers.A, (byte)15, "HEX('F') == 15");
    AssertTrue((m.Cpu.Registers.F & 1) == 0, "HEX('F') CF=0");

    var (okHexBad1, _) = RunSubroutine(m, 0x03F9, a: (byte)':');
    AssertTrue(okHexBad1 && (m.Cpu.Registers.F & 1) != 0, "HEX(':') returns CF=1");
    var (okHexBad2, _) = RunSubroutine(m, 0x03F9, a: (byte)'G');
    AssertTrue(okHexBad2 && (m.Cpu.Registers.F & 1) != 0, "HEX('G') returns CF=1");

    // HLHEX ($0410): 4 chars at DE -> HL (CF=0), preserves BC/DE
    Encoding.ASCII.GetBytes("31A512G4").CopyTo(m.Memory.Ram, 0x2400);
    var (okHlHex, _) = RunSubroutine(m, 0x0410, bc: 0x4444, de: 0x2400);
    AssertTrue(okHlHex, "HLHEX valid completes");
    AssertTrue((m.Cpu.Registers.F & 1) == 0, "HLHEX valid CF=0");
    AssertEqual((ushort)m.Cpu.Registers.HL, (ushort)0x31A5, "HLHEX('31A5') == $31A5");
    AssertEqual((ushort)m.Cpu.Registers.BC, (ushort)0x4444, "HLHEX preserves BC");
    AssertEqual((ushort)m.Cpu.Registers.DE, (ushort)0x2400, "HLHEX preserves DE");

    var (okHlHexBad, _) = RunSubroutine(m, 0x0410, de: 0x2404);
    AssertTrue(okHlHexBad && (m.Cpu.Registers.F & 1) != 0, "HLHEX('12G4') returns CF=1");

    // 2HEX ($041F): 2 chars at DE -> A (CF=0), preserves BC/HL
    Encoding.ASCII.GetBytes("A5Z1").CopyTo(m.Memory.Ram, 0x2410);
    var (okTwoHex, _) = RunSubroutine(m, 0x041F, bc: 0x5555, de: 0x2410, hl: 0x6666);
    AssertTrue(okTwoHex, "2HEX valid completes");
    AssertTrue((m.Cpu.Registers.F & 1) == 0, "2HEX valid CF=0");
    AssertEqual((byte)m.Cpu.Registers.A, (byte)0xA5, "2HEX('A5') == $A5");
    AssertEqual((ushort)m.Cpu.Registers.BC, (ushort)0x5555, "2HEX preserves BC");
    AssertEqual((ushort)m.Cpu.Registers.HL, (ushort)0x6666, "2HEX preserves HL");

    var (okTwoHexBad, _) = RunSubroutine(m, 0x041F, de: 0x2412);
    AssertTrue(okTwoHexBad && (m.Cpu.Registers.F & 1) != 0, "2HEX('Z1') returns CF=1");

    // ?PONT ($0FB1): -> HL = cursor VRAM address ($D000 + Y*40 + X), preserves AF/BC/DE
    m.Memory.Ram[0x1171] = 5;
    m.Memory.Ram[0x1172] = 2;
    var (okPont, _) = RunSubroutine(m, 0x0FB1, a: 0x77, bc: 0x7777, de: 0x8888);
    AssertTrue(okPont, "?PONT completes");
    AssertEqual((ushort)m.Cpu.Registers.HL, (ushort)0xD055, "?PONT(5,2) == $D055");
    AssertEqual((byte)m.Cpu.Registers.A, (byte)0x77, "?PONT preserves A");
    AssertEqual((ushort)m.Cpu.Registers.BC, (ushort)0x7777, "?PONT preserves BC");
    AssertEqual((ushort)m.Cpu.Registers.DE, (ushort)0x8888, "?PONT preserves DE");
}

// 18. GETL ($0003) genuine-compatible AF preservation & $1B/$0D on BREAK, and MUSIC ($0030) $CB terminator
{
    void RunWithKeys(Mz1500Machine m, byte[] prog, Action<int> onFrame, int maxFrames = 120)
    {
        Array.Copy(prog, 0, m.Memory.Ram, 0x2000, prog.Length);
        m.Cpu.Registers.PC = 0x2000;
        m.Cpu.Registers.SP = unchecked((short)0x10F0);
        int haltDonePc = 0x2000 + prog.Length;
        for (int f = 0; f < maxFrames && m.Cpu.Registers.PC != haltDonePc; f++)
        {
            onFrame(f);
            m.RunFrame();
        }
    }

    // 18a. Normal GETL with CF=1 on entry: AF (incl. CF=1) must be preserved, buffer gets "HI\r\0"
    var m1 = BootToMenu();
    byte[] progNormal = [
        0x01, 0x34, 0x12,       // LD BC, $1234
        0x11, 0x00, 0x25,       // LD DE, $2500
        0x21, 0xBC, 0x9A,       // LD HL, $9ABC
        0x3E, 0x5A,             // LD A, $5A
        0x37,                   // SCF (CF=1 on entry!)
        0xCD, 0x03, 0x00,       // CALL $0003
        0x76                    // HALT
    ];
    RunWithKeys(m1, progNormal, f =>
    {
        if (f == 4) m1.Keyboard.SetKey('H', true);
        if (f == 8) m1.Keyboard.SetKey('H', false);
        if (f == 12) m1.Keyboard.SetKey('I', true);
        if (f == 16) m1.Keyboard.SetKey('I', false);
        if (f == 20) m1.Keyboard.SetKey(0x0D, true);
        if (f == 24) m1.Keyboard.SetKey(0x0D, false);
    });
    AssertEqual(m1.Cpu.Registers.PC, (ushort)(0x2000 + progNormal.Length), "GETL normal completes");
    AssertEqual((byte)m1.Cpu.Registers.A, (byte)0x5A, "GETL normal preserves A");
    AssertTrue((m1.Cpu.Registers.F & 1) != 0, "GETL normal preserves entry CF=1");
    AssertEqual((ushort)m1.Cpu.Registers.BC, (ushort)0x1234, "GETL normal preserves BC");
    AssertEqual((ushort)m1.Cpu.Registers.DE, (ushort)0x2500, "GETL normal preserves DE");
    AssertEqual((ushort)m1.Cpu.Registers.HL, (ushort)0x9ABC, "GETL normal preserves HL");
    AssertEqual(m1.Memory.Ram[0x2500], (byte)'H', "GETL normal buf[0]=='H'");
    AssertEqual(m1.Memory.Ram[0x2501], (byte)'I', "GETL normal buf[1]=='I'");
    AssertEqual(m1.Memory.Ram[0x2502], (byte)0x0D, "GETL normal buf[2]==$0D");

    // 18b. SHIFT+BREAK on GETL with CF=0 on entry: preserves CF=0 & all regs, writes $1B,$0D,$00
    var m2 = BootToMenu();
    byte[] progBrk = [
        0x01, 0x22, 0x11,       // LD BC, $1122
        0x11, 0x20, 0x25,       // LD DE, $2520
        0x21, 0x44, 0x33,       // LD HL, $3344
        0x3E, 0xA5,             // LD A, $A5
        0xB7,                   // OR A (CF=0 on entry!)
        0xCD, 0x03, 0x00,       // CALL $0003
        0x76                    // HALT
    ];
    RunWithKeys(m2, progBrk, f =>
    {
        if (f == 4) m2.Keyboard.SetKey(0x10, true);
        if (f == 6) m2.Keyboard.SetKey(0x08, true);
        if (f == 12) m2.Keyboard.SetKey(0x08, false);
        if (f == 14) m2.Keyboard.SetKey(0x10, false);
    });
    AssertEqual(m2.Cpu.Registers.PC, (ushort)(0x2000 + progBrk.Length), "GETL BREAK completes");
    AssertEqual((byte)m2.Cpu.Registers.A, (byte)0xA5, "GETL BREAK preserves A");
    AssertTrue((m2.Cpu.Registers.F & 1) == 0, "GETL BREAK preserves entry CF=0");
    AssertEqual((ushort)m2.Cpu.Registers.BC, (ushort)0x1122, "GETL BREAK preserves BC");
    AssertEqual((ushort)m2.Cpu.Registers.DE, (ushort)0x2520, "GETL BREAK preserves DE");
    AssertEqual((ushort)m2.Cpu.Registers.HL, (ushort)0x3344, "GETL BREAK preserves HL");
    AssertEqual(m2.Memory.Ram[0x2520], (byte)0x1B, "GETL BREAK writes $1B at start");
    AssertEqual(m2.Memory.Ram[0x2521], (byte)0x0D, "GETL BREAK writes $0D next");

    // 18c. MUSIC ($0030) terminates on $CB (manual end mark) as well as $C8 and $0D
    var m3 = BootToMenu();
    m3.Memory.Ram[0x2600] = (byte)'C';
    m3.Memory.Ram[0x2601] = (byte)'0';
    m3.Memory.Ram[0x2602] = 0xCB;
    byte[] progMus = [
        0x3E, 0x07,             // LD A, 7
        0xCD, 0x41, 0x00,       // CALL $0041 (TEMPO 7)
        0x11, 0x00, 0x26,       // LD DE, $2600
        0xCD, 0x30, 0x00,       // CALL $0030 (MUSIC)
        0x76                    // HALT
    ];
    RunWithKeys(m3, progMus, _ => { }, maxFrames: 240);
    AssertEqual(m3.Cpu.Registers.PC, (ushort)(0x2000 + progMus.Length), "MUSIC terminates on $CB");
    AssertTrue((m3.Cpu.Registers.F & 1) == 0, "MUSIC $CB ends with CF=0");
}

// 19. $05 toggles CG-I/CG-II (bit 7 of $D800) in PRNT/PRNT_C without printing $F5
{
    var m = BootToMenu();
    m.Memory.Ram[0x1171] = 0;
    m.Memory.Ram[0x1172] = 0;
    for (int i = 0; i < 10; i++) m.Memory.Vram[0x800 + i] = 0x25;

    // PRNT_C($05) returns C=$F5 without advancing cursor
    var (okC5, _) = RunSubroutine(m, 0x0946, bc: 0x1205, de: 0x5678, hl: 0x9ABC);
    AssertTrue(okC5, "PRNT_C($05) completes");
    AssertEqual(m.Cpu.Registers.C, (byte)0xF5, "PRNT_C($05) returns C=$F5");
    AssertEqual(m.Memory.Ram[0x1171], (byte)0, "PRNT_C($05) does not advance cursor X");
    AssertEqual((ushort)m.Cpu.Registers.DE, (ushort)0x5678, "PRNT_C($05) preserves DE");
    AssertEqual((ushort)m.Cpu.Registers.HL, (ushort)0x9ABC, "PRNT_C($05) preserves HL");

    // Next printable 'A' gets $25 | $80 = $A5 (CG-II)
    RunSubroutine(m, 0x0012, a: (byte)'A');
    AssertEqual(m.Memory.Vram[0], (byte)0x01, "CG-II 'A' writes display code $01");
    AssertEqual(m.Memory.Vram[0x800 + 0], (byte)0xA5, "CG-II 'A' preserves color & sets bit 7 ($A5)");

    // $06 is ignored (does not reset CG-II), next 'B' still gets $A5
    RunSubroutine(m, 0x0012, a: 0x06);
    AssertEqual(m.Memory.Ram[0x1171], (byte)1, "PRNT($06) does not advance cursor");
    RunSubroutine(m, 0x0012, a: (byte)'B');
    AssertEqual(m.Memory.Vram[0x800 + 1], (byte)0xA5, "CG-II persists across $06");

    // Second $05 returns to CG-I, clears bit 7 on existing $F1 attr while keeping $71 color
    m.Memory.Vram[0x800 + 2] = 0xF1;
    var (okP5, _) = RunSubroutine(m, 0x0012, a: 0x05);
    AssertTrue(okP5, "PRNT($05) completes");
    AssertEqual(m.Cpu.Registers.A, (byte)0x05, "PRNT($05) preserves A");
    RunSubroutine(m, 0x0012, a: (byte)'C');
    AssertEqual(m.Memory.Vram[0x800 + 2], (byte)0x71, "CG-I clears bit 7 while preserving color ($F1->$71)");

    // MSG ($0015) with $05-toggled hiragana/katakana QD swap prompt
    RunSubroutine(m, 0x0012, a: 0x16); // CLS -> cursor (0,0), CG-I stays active
    m.Memory.Ram[0x1171] = 8;
    m.Memory.Ram[0x1172] = 9;
    byte[] qdPrompt = [
        (byte)'Q', (byte)'D',
        0x05, 0xA9,
        0x05, (byte)'B', 0xB2, 0xBD,
        0x05, 0x86,
        0x05, 0x9E, 0x8F, 0xA4,
        0x05, 0x9C, 0xA3,
        0x05, 0x84, 0x97, 0x90,
        0x05, 0x86, 0x95, 0x9C, 0xA3, 0x98, 0xA0, 0xBE, 0x9B, 0x92,
        0x05, 0x81,
        0x00
    ];
    Array.Copy(qdPrompt, 0, m.Memory.Ram, 0x3100, qdPrompt.Length);
    RunSubroutine(m, 0x0015, de: 0x3100);
    AssertEqual(m.Memory.Ram[0x1171], (byte)33, "QD swap prompt fits on 1 line (25 chars, end X=33)");
    AssertEqual(m.Memory.Ram[0x1172], (byte)9, "QD swap prompt stays on row 9");
    AssertEqual(m.Memory.Vram[9 * 40 + 10], (byte)0x8B, "QD swap prompt col 10 is 'no' ($8B, no $F5)");
    AssertEqual(m.Memory.Vram[0x800 + 9 * 40 + 10], (byte)0xF1, "QD swap prompt 'no' uses CG-II ($F1)");
    AssertEqual(m.Memory.Vram[0x800 + 9 * 40 + 11], (byte)0x71, "QD swap prompt 'B' uses CG-I ($71)");
    AssertEqual(m.Memory.Vram[0x800 + 9 * 40 + 14], (byte)0xF1, "QD swap prompt 'wo' uses CG-II ($F1)");
    AssertEqual(m.Memory.Vram[0x800 + 9 * 40 + 15], (byte)0x71, "QD swap prompt 'se' uses CG-I ($71)");
    AssertEqual(m.Memory.Vram[0x800 + 9 * 40 + 18], (byte)0xF1, "QD swap prompt 'shi' uses CG-II ($F1)");
    AssertEqual(m.Memory.Vram[0x800 + 9 * 40 + 23], (byte)0xF1, "QD swap prompt 'wo..' uses CG-II ($F1)");
    AssertEqual(m.Memory.Vram[0x800 + 9 * 40 + 32], (byte)0x71, "QD swap prompt '。' uses CG-I ($71)");
}

Console.WriteLine($"Regression Summary: {passed} passed, {failed} failed");
return failed == 0 ? 0 : 1;
