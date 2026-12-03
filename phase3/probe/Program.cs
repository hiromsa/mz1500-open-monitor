// Phase 3 prep probe: black-box observation of 8253/8255 initialisation
// during monitor cold start. No ROM code is read or disassembled; the
// probe only samples the emulator's own device state (via reflection)
// and the events the emulator itself raises, once per video frame.
//
// Usage: probe --roms <dir> --frames <n> --out <prefix> [--label <name>]
// Output: <prefix>.csv (per-frame state), <prefix>.log (summary + events).
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using Mz1500.Core.Machine;

string? roms = null, outPrefix = null, label = "probe", qd = null;
int frames = 150, watchFrames = 0, forcePA4Frame = -1, pokeFFC2Frame = -1;

for (int i = 0; i < args.Length; i++)
{
    switch (args[i])
    {
        case "--roms": roms = args[++i]; break;
        case "--frames": frames = int.Parse(args[++i]); break;
        case "--out": outPrefix = args[++i]; break;
        case "--label": label = args[++i]; break;
        case "--qd": qd = args[++i]; break;
        case "--watchframes": watchFrames = int.Parse(args[++i]); break;
        case "--forcePA4": forcePA4Frame = int.Parse(args[++i]); break;
        case "--pokeFFC2": pokeFFC2Frame = int.Parse(args[++i]); break;
    }
}
if (roms is null || outPrefix is null)
{
    Console.WriteLine("usage: probe --roms <dir> --frames <n> --out <prefix> [--label <name>]");
    return;
}

// --- reflection accessors (emulator's own device state; read-only) ---
static FieldInfo F(Type t, string name) =>
    t.GetField(name, BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance)
    ?? throw new MissingFieldException(t.Name, name);

var pitCountersField = F(typeof(Mz1500.Core.Io.I8253), "counters");
var counterType = pitCountersField.FieldType.GetElementType()!;
var cfCtrl = F(counterType, "ControlRegister");
var cfMode = F(counterType, "Mode");
var cfCntReg = F(counterType, "CountRegister");
var cfCount = F(counterType, "Count");
var cfStarted = F(counterType, "Started");
var cfGate = F(counterType, "Gate");
var cfOut = F(counterType, "Out");

var ppiWrField = F(typeof(Mz1500.Core.Io.I8255), "writeRegister");
var ppiRdField = F(typeof(Mz1500.Core.Io.I8255), "readRegister");
var ppiMaskField = F(typeof(Mz1500.Core.Io.I8255), "readMask");

var videoStatusField = F(typeof(Mz1500Machine), "videoStatus");
var videoStatusType = videoStatusField.FieldType;
var vsHBlank = videoStatusType.GetProperty("HBlank")!;
var vsTempo = videoStatusType.GetProperty("Tempo")!;

// Z80 PIO state (ports[0]=A, ports[1]=B): Mode, Direction, Mask,
// Vector, InterruptControl, InterruptEnabled, InterruptRequested,
// OutputRegister, InputRegister
var pioPortsField = F(typeof(Mz1500.Core.Io.Z80Pio), "ports");
var pioPortType = pioPortsField.FieldType.GetElementType()!;
var pfMode = F(pioPortType, "Mode");
var pfDir = F(pioPortType, "Direction");
var pfMask = F(pioPortType, "Mask");
var pfVector = F(pioPortType, "Vector");
var pfIntCtl = F(pioPortType, "InterruptControl");
var pfIntEn = F(pioPortType, "InterruptEnabled");
var pfIntReq = F(pioPortType, "InterruptRequested");
var pfOut = F(pioPortType, "OutputRegister");
var pfIn = F(pioPortType, "InputRegister");

var machine = new Mz1500Machine();

// Chain the memory-bus hook to observe MMIO accesses made while the CPU
// is inside the $08D0-$08E0 window (the BASIC hang loop). The original
// hook (video wait states) is preserved and called first.
var memoryBusField = F(typeof(Mz1500Machine), "memoryBus");
var memoryBus = memoryBusField.GetValue(machine)!;
var hookProp = memoryBus.GetType().GetProperty("MemoryAccessHook")!;
var origHook = (Action<int>?)hookProp.GetValue(memoryBus);
var mmioAccesses = new List<(long t, int pc, int addr)>();
var mmioCounts = new Dictionary<int, int>();
// During the watch phase, record every bus access made while the CPU is
// inside the $08D0-$08E0 loop window, except fetches of the loop's own
// bytes: the remaining addresses are exactly what the loop polls.
bool watchLoopAccesses = false;
var loopAccesses = new Dictionary<int, int>();
hookProp.SetValue(memoryBus, new Action<int>(addr =>
{
    origHook?.Invoke(addr);
    int pc = machine.Cpu.Registers.PC;
    if (pc is >= 0x08D0 and <= 0x08E0 && addr is >= 0xE000 and <= 0xE00F)
    {
        if (mmioAccesses.Count < 200)
            mmioAccesses.Add((machine.Cpu.TStatesElapsed, pc, addr));
        mmioCounts[addr] = mmioCounts.GetValueOrDefault(addr) + 1;
    }
    if (watchLoopAccesses && pc is >= 0x08D0 and <= 0x08E0 && addr is < 0x08D0 or > 0x08E0)
        loopAccesses[addr] = loopAccesses.GetValueOrDefault(addr) + 1;
}));

string PioState()
{
    var ports = (Array)pioPortsField.GetValue(machine.Pio)!;
    var parts = new List<string>();
    for (int i = 0; i < 2; i++)
    {
        var p = ports.GetValue(i)!;
        parts.Add($"{(char)('A' + i)}:mode={(byte)pfMode.GetValue(p)!:X2},dir={(byte)pfDir.GetValue(p)!:X2}," +
                  $"mask={(byte)pfMask.GetValue(p)!:X2},vec={(byte)pfVector.GetValue(p)!:X2}," +
                  $"ictl={(byte)pfIntCtl.GetValue(p)!:X2},ien={(bool)pfIntEn.GetValue(p)!}," +
                  $"ireq={(bool)pfIntReq.GetValue(p)!},out={(byte)pfOut.GetValue(p)!:X2}," +
                  $"in={(byte)pfIn.GetValue(p)!:X2}");
    }
    return string.Join(" | ", parts);
}
machine.LoadRoms(roms);
if (qd is not null) machine.QuickDisk.OpenDisk(qd);

var portCEvents = new List<(long t, byte v)>();
var pitOutEvents = new List<(long t, int ch, bool level)>();
machine.Ppi.PortCWritten += v => portCEvents.Add((machine.Cpu.TStatesElapsed, v));
machine.Pit.OutputChanged += (ch, level, t) => pitOutEvents.Add(((long)t, ch, level));

machine.Reset();

string VramLine(int y)
{
    var line = new char[40];
    for (int x = 0; x < 40; x++)
    {
        int code = machine.Memory.Vram[y * 40 + x];
        line[x] = code switch
        {
            0x00 => ' ',
            >= 0x01 and <= 0x1A => (char)('A' + code - 0x01),
            0x1B => '+',
            >= 0x20 and <= 0x29 => (char)('0' + code - 0x20),
            0x2A => '-',
            0x2B => '=',
            0x2C => ';',
            0x2D => '/',
            0x2E => '.',
            0x2F => '\'',
            0x41 => '<',
            0x47 => '>',
            0x4F => ':',
            0x61 => '!',
            0x62 => '"',
            0x63 => '#',
            0x64 => '$',
            0x65 => '%',
            0x66 => '&',
            0x68 => '(',
            0x69 => ')',
            0x6B => '*',
            _ => '~',
        };
    }
    return new string(line);
}

string PitState()
{
    var counters = (Array)pitCountersField.GetValue(machine.Pit)!;
    var parts = new List<string>();
    for (int ch = 0; ch < 3; ch++)
    {
        var c = counters.GetValue(ch)!;
        parts.Add($"{ch}:ctrl={(byte)cfCtrl.GetValue(c)!:X2},mode={(int)cfMode.GetValue(c)!}," +
                  $"reg={(ushort)cfCntReg.GetValue(c)!:X4},cnt={(int)cfCount.GetValue(c)!:X}," +
                  $"st={(bool)cfStarted.GetValue(c)!},gt={(bool)cfGate.GetValue(c)!},out={(bool)cfOut.GetValue(c)!}");
    }
    return string.Join(" | ", parts);
}

string PpiState(out byte pcRead, out byte e008)
{
    var wr = (byte[])ppiWrField.GetValue(machine.Ppi)!;
    var rd = (byte[])ppiRdField.GetValue(machine.Ppi)!;
    var mask = (byte[])ppiMaskField.GetValue(machine.Ppi)!;
    pcRead = machine.Ppi.Read(0xE002);
    var vs = videoStatusField.GetValue(machine)!;
    bool hb = (bool)vsHBlank.GetValue(vs)!;
    bool tp = (bool)vsTempo.GetValue(vs)!;
    e008 = (byte)((hb ? 0 : 0x80) | (tp ? 1 : 0) | 0x7E);
    return $"wr=[{wr[0]:X2} {wr[1]:X2} {wr[2]:X2}] rd=[{rd[0]:X2} {rd[1]:X2} {rd[2]:X2}] " +
           $"mask=[{mask[0]:X2} {mask[1]:X2} {mask[2]:X2}] pcRead={pcRead:X2} e008={e008:X2}";
}

using var csv = new StreamWriter(outPrefix + ".csv");
csv.WriteLine("frame,t,pc,c0_ctrl,c0_mode,c0_reg,c0_cnt,c0_st,c0_gt,c0_out,c1_ctrl,c1_mode,c1_reg,c1_cnt,c1_st,c1_gt,c1_out,c2_ctrl,c2_mode,c2_reg,c2_cnt,c2_st,c2_gt,c2_out,ppi_wr0,ppi_wr1,ppi_wr2,ppi_rd0,ppi_rd1,ppi_rd2,ppi_m0,ppi_m1,ppi_m2,pcRead,e008,pioA_mode,pioA_dir,pioA_mask,pioA_vec,pioA_ictl,pioA_ien,pioA_ireq,pioA_out,pioA_in,pioB_mode,pioB_dir,pioB_mask,pioB_vec,pioB_ictl,pioB_ien,pioB_ireq,pioB_out,pioB_in,menu");

string ConfigState()
{
    var counters = (Array)pitCountersField.GetValue(machine.Pit)!;
    var parts = new List<string>();
    for (int ch = 0; ch < 3; ch++)
    {
        var c = counters.GetValue(ch)!;
        parts.Add($"{ch}:ctrl={(byte)cfCtrl.GetValue(c)!:X2},mode={(int)cfMode.GetValue(c)!}," +
                  $"reg={(ushort)cfCntReg.GetValue(c)!:X4},st={(bool)cfStarted.GetValue(c)!}," +
                  $"gt={(bool)cfGate.GetValue(c)!}");
    }
    var wr = (byte[])ppiWrField.GetValue(machine.Ppi)!;
    var mask = (byte[])ppiMaskField.GetValue(machine.Ppi)!;
    parts.Add($"ppiWr=[{wr[0]:X2} {wr[1]:X2} {wr[2]:X2}] mask=[{mask[0]:X2} {mask[1]:X2} {mask[2]:X2}]");
    parts.Add("pio[" + PioState() + "]");
    return string.Join(" | ", parts);
}

string prevConfig = "";
int menuFrame = -1;
var transitions = new List<string>();

for (int f = 0; f < frames; f++)
{
    machine.RunFrame();
    if (f == forcePA4Frame)
    {
        // Drive PIO port A bit 4 (8253 OUT0) high from the test bench:
        // simulates ch0's OUT having gone high. If the hung loop is
        // waiting on PA4, BASIC should proceed from here.
        machine.Pio.SetPortAInput(0x10, 0x10);
        Console.WriteLine($"forcePA4 applied at frame {f} (T={machine.Cpu.TStatesElapsed}, PC={machine.Cpu.Registers.PC:X4})");
    }
    if (pokeFFC2Frame >= 0 && f >= pokeFFC2Frame)
    {
        // Test-bench poke: force the polled word $FFC2 to zero at every
        // frame boundary, to see whether the hung routine is waiting for
        // it to become zero.
        machine.Memory.Ram[0xFFC2] = 0;
        machine.Memory.Ram[0xFFC3] = 0;
    }
    string cfg = ConfigState();
    if (prevConfig != "" && cfg != prevConfig)
        transitions.Add($"frame {f}: {cfg}");
    prevConfig = cfg;
    string pit = PitState();
    string ppi = PpiState(out byte pcRead, out byte e008);

    // CSV row (parse pit/ppi fields again via reflection-free text split is
    // fragile; instead re-derive numbers from the objects directly)
    var counters = (Array)pitCountersField.GetValue(machine.Pit)!;
    var row = new List<string> { f.ToString(), machine.Cpu.TStatesElapsed.ToString(), machine.Cpu.Registers.PC.ToString("X4") };
    for (int ch = 0; ch < 3; ch++)
    {
        var c = counters.GetValue(ch)!;
        row.Add(((byte)cfCtrl.GetValue(c)!).ToString("X2"));
        row.Add(((int)cfMode.GetValue(c)!).ToString());
        row.Add(((ushort)cfCntReg.GetValue(c)!).ToString("X4"));
        row.Add(((int)cfCount.GetValue(c)!).ToString("X"));
        row.Add(((bool)cfStarted.GetValue(c)!).ToString());
        row.Add(((bool)cfGate.GetValue(c)!).ToString());
        row.Add(((bool)cfOut.GetValue(c)!).ToString());
    }
    var wr = (byte[])ppiWrField.GetValue(machine.Ppi)!;
    var rd = (byte[])ppiRdField.GetValue(machine.Ppi)!;
    var mask = (byte[])ppiMaskField.GetValue(machine.Ppi)!;
    row.AddRange(new[] { wr[0].ToString("X2"), wr[1].ToString("X2"), wr[2].ToString("X2"),
                         rd[0].ToString("X2"), rd[1].ToString("X2"), rd[2].ToString("X2"),
                         mask[0].ToString("X2"), mask[1].ToString("X2"), mask[2].ToString("X2"),
                         pcRead.ToString("X2"), e008.ToString("X2") });
    var pioPorts = (Array)pioPortsField.GetValue(machine.Pio)!;
    for (int pi = 0; pi < 2; pi++)
    {
        var p = pioPorts.GetValue(pi)!;
        row.AddRange(new[]
        {
            ((byte)pfMode.GetValue(p)!).ToString("X2"), ((byte)pfDir.GetValue(p)!).ToString("X2"),
            ((byte)pfMask.GetValue(p)!).ToString("X2"), ((byte)pfVector.GetValue(p)!).ToString("X2"),
            ((byte)pfIntCtl.GetValue(p)!).ToString("X2"), ((bool)pfIntEn.GetValue(p)!).ToString(),
            ((bool)pfIntReq.GetValue(p)!).ToString(), ((byte)pfOut.GetValue(p)!).ToString("X2"),
            ((byte)pfIn.GetValue(p)!).ToString("X2"),
        });
    }
    string allText = "";
    for (int y = 0; y < 25; y++) allText += VramLine(y);
    bool menu = allText.Contains("FLOPPY"); // both monitors' menus list "F: FLOPPY DISK"
    if (menu && menuFrame < 0) menuFrame = f;
    row.Add(menu ? "1" : "0");
    csv.WriteLine(string.Join(",", row));
}
csv.Flush();

File.WriteAllBytes(outPrefix + ".ram.bin", machine.Memory.Ram);
Console.WriteLine($"RAM snapshot at end of boot phase written to {outPrefix}.ram.bin (PC={machine.Cpu.Registers.PC:X4})");

// --- optional watch phase: after boot, keep running and log the timer
// interrupt chain (ch1/ch2 OUT transitions, /INT line state) per frame ---
if (watchFrames > 0)
{
    int watchStartEvents = pitOutEvents.Count;
    using var wcsv = new StreamWriter(outPrefix + ".watch.csv");
    wcsv.WriteLine("frame,t,pc,pcLo,pcHi,ch1out,ch2out,pc2gate,intActive,ch1events,ch2events");
    int pcLo = 0xFFFF, pcHi = 0;
    int ch1ev = 0, ch2ev = 0;
    int prevEvents = pitOutEvents.Count;
    watchLoopAccesses = true;
    for (int f = 0; f < watchFrames; f++)
    {
        machine.RunFrame();
        if (pokeFFC2Frame >= 0 && frames + f >= pokeFFC2Frame)
        {
            machine.Memory.Ram[0xFFC2] = 0;
            machine.Memory.Ram[0xFFC3] = 0;
        }
        if (frames + f == forcePA4Frame)
        {
            machine.Pio.SetPortAInput(0x10, 0x10);
            Console.WriteLine($"forcePA4 applied at watch frame {f} (absolute {frames + f}, T={machine.Cpu.TStatesElapsed}, PC={machine.Cpu.Registers.PC:X4})");
        }
        int pc = machine.Cpu.Registers.PC;
        if (pc < pcLo) pcLo = pc;
        if (pc > pcHi) pcHi = pc;
        bool ch1out = machine.Pit.GetOutput(1);
        bool ch2out = machine.Pit.GetOutput(2);
        var wr = (byte[])ppiWrField.GetValue(machine.Ppi)!;
        bool pc2gate = (wr[2] & 0x04) != 0;
        bool intActive = ch2out && pc2gate;
        int newEv = pitOutEvents.Count - prevEvents;
        int c1 = 0, c2 = 0;
        for (int i = prevEvents; i < pitOutEvents.Count; i++)
        {
            if (pitOutEvents[i].ch == 1) c1++;
            if (pitOutEvents[i].ch == 2) c2++;
        }
        prevEvents = pitOutEvents.Count;
        ch1ev += c1; ch2ev += c2;
        wcsv.WriteLine($"{f},{machine.Cpu.TStatesElapsed},{pc:X4},{pcLo:X4},{pcHi:X4},{ch1out},{ch2out},{pc2gate},{intActive},{c1},{c2}");
    }
    wcsv.Flush();
    watchLoopAccesses = false;
    Console.WriteLine($"watch: frames={watchFrames} pcRange={pcLo:X4}..{pcHi:X4} ch1events={ch1ev} ch2events={ch2ev} totalPitEvents={pitOutEvents.Count - watchStartEvents}");
    Console.WriteLine("loop-window bus accesses (addr outside $08D0-$08E0, PC inside it):");
    foreach (var kv in loopAccesses.OrderByDescending(kv => kv.Value).Take(20))
        Console.WriteLine($"  ${kv.Key:X4}: {kv.Value}");
}

using var log = new StreamWriter(outPrefix + ".log");
log.WriteLine($"label={label} roms={roms} frames={frames} qd={qd} watchFrames={watchFrames}");
log.WriteLine($"menuFrame={menuFrame} (first frame whose VRAM contains FLOPPY, i.e. the F/Q/C/M menu)");
log.WriteLine($"final PC={machine.Cpu.Registers.PC:X4} T={machine.Cpu.TStatesElapsed}");
log.WriteLine();
log.WriteLine("== state transitions (frame, full state) ==");
foreach (var t in transitions) log.WriteLine(t);
log.WriteLine();
log.WriteLine($"== PortCWritten events ({portCEvents.Count}) ==");
foreach (var (t, v) in portCEvents) log.WriteLine($"  T={t} value=${v:X2}");
log.WriteLine();
log.WriteLine($"== Pit OutputChanged events ({pitOutEvents.Count}) ==");
var byCh = new Dictionary<int, int>();
for (int i = 0; i < pitOutEvents.Count; i++)
{
    var (t, ch, level) = pitOutEvents[i];
    byCh[ch] = byCh.GetValueOrDefault(ch) + 1;
    if (i < 60)
        log.WriteLine($"  T={t} ch{ch} -> {(level ? 1 : 0)}");
}
log.WriteLine($"  counts per channel: " + string.Join(", ", byCh.Select(kv => $"ch{kv.Key}={kv.Value}")));
log.WriteLine();
using (var ev = new StreamWriter(outPrefix + ".events.csv"))
{
    ev.WriteLine("t,ch,level");
    foreach (var (t, ch, level) in pitOutEvents)
        ev.WriteLine($"{t},{ch},{(level ? 1 : 0)}");
}
log.WriteLine($"full Pit event list written to {outPrefix}.events.csv");
log.WriteLine();
log.WriteLine($"== MMIO accesses while PC in $08D0-$08E0 (first {mmioAccesses.Count} shown, totals by address) ==");
foreach (var (t, pc, addr) in mmioAccesses)
    log.WriteLine($"  T={t} PC={pc:X4} addr=${addr:X4}");
log.WriteLine("  totals: " + string.Join(", ", mmioCounts.Select(kv => $"${kv.Key:X4}x{kv.Value}")));
log.WriteLine($"== final PIO state ==\n  {PioState()}");
log.WriteLine($"== final PIT ==\n  {PitState()}");
log.WriteLine($"== final PPI ==\n  {PpiState(out _, out _)}");
log.WriteLine("== VRAM text at end ==");
for (int y = 0; y < 10; y++) log.WriteLine($"|{VramLine(y)}|");
log.Flush();

Console.WriteLine($"label={label} menuFrame={menuFrame} finalPC={machine.Cpu.Registers.PC:X4}");
Console.WriteLine($"transitions={transitions.Count} portCEvents={portCEvents.Count} pitOutEvents={pitOutEvents.Count}");
Console.WriteLine($"wrote {outPrefix}.csv / {outPrefix}.log");
