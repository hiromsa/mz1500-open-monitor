// Phase 2 entry-test harness: pokes a small test program at $1200,
// runs frames with scheduled keys, dumps result RAM / VRAM text / PPM,
// and can capture + decode CMT SAVE output from port C bit 1 (WDATA).
using System;
using System.Collections.Generic;
using System.IO;
using Mz1500.Core.Machine;
using Mz1500.Core.Video;

string? roms = null, bin = null, tape = null, ppm = null, savecap = null;
int frames = 600, loadAddr = 0x1200, preFrames = 0;
bool noPc = false;
var keyEvents = new List<(int frame, int vk, bool down)>();
var preKeyEvents = new List<(int frame, int vk, bool down)>();
var pokes = new List<(int addr, byte[] data)>();
var dumps = new List<(int addr, int len)>();

int Hex(string s) => Convert.ToInt32(s, 16);

for (int i = 0; i < args.Length; i++)
{
    switch (args[i])
    {
        case "--roms": roms = args[++i]; break;
        case "--bin": bin = args[++i]; break;
        case "--tape": tape = args[++i]; break;
        case "--ppm": ppm = args[++i]; break;
        case "--savecap": savecap = args[++i]; break;
        case "--frames": frames = int.Parse(args[++i]); break;
        case "--bootframes": preFrames = int.Parse(args[++i]); break;
        case "--preframes": preFrames = int.Parse(args[++i]); break;
        case "--nopc": noPc = true; break;
        case "--load": loadAddr = Hex(args[++i]); break;
        case "--key":
        case "--prekey":
        {
            // VK@DOWN:UP ; VK = hex (e.g. 0x4B), single char, or CR/SPACE/SHIFT
            var target = args[i] == "--prekey" ? preKeyEvents : keyEvents;
            var spec = args[++i];
            var at = spec.Split('@');
            int vk = at[0] switch
            {
                "CR" => 0x0D,
                "SPACE" => 0x20,
                "SHIFT" => 0x10,
                "CTRL" => 0x11,
                _ => at[0].StartsWith("0x") ? Hex(at[0][2..]) : at[0][0],
            };
            var du = at[1].Split(':');
            target.Add((int.Parse(du[0]), vk, true));
            target.Add((int.Parse(du[1]), vk, false));
            break;
        }
        case "--poke":
        {
            var p = args[++i].Split(':');
            pokes.Add((Hex(p[0]), Convert.FromHexString(p[1])));
            break;
        }
        case "--pokefile":
        {
            var p = args[++i].Split(':');
            pokes.Add((Hex(p[0]), File.ReadAllBytes(p[1])));
            break;
        }
        case "--dump":
        {
            var p = args[++i].Split(',');
            dumps.Add((Hex(p[0]), Hex(p[1])));
            break;
        }
    }
}

var machine = new Mz1500Machine();
machine.LoadRoms(roms!);
if (tape is not null) machine.DataRecorder.OpenTape(tape);
machine.Reset();
if (bin is not null)
    File.ReadAllBytes(bin).CopyTo(machine.Memory.Ram, loadAddr);
foreach (var (addr, data) in pokes)
    data.CopyTo(machine.Memory.Ram, addr);
// Pre-phase: let the monitor boot and optionally interact with it
// (e.g. genuine monitor: M -> J1200) before the test phase starts.
for (int f = 0; f < preFrames; f++)
{
    foreach (var (frame, vk, down) in preKeyEvents)
        if (frame == f) machine.Keyboard.SetKey(vk, down);
    machine.RunFrame();
}
if (bin is not null && !noPc)
{
    machine.Cpu.Registers.PC = (ushort)loadAddr;
    machine.Cpu.Registers.SP = unchecked((short)0x10F0);
}

var transitions = new List<(long t, int level)>();
if (savecap is not null)
{
    int last = -1;
    machine.Ppi.PortCWritten += v =>
    {
        int lvl = (v >> 1) & 1;
        if (lvl != last)
        {
            transitions.Add((machine.Cpu.TStatesElapsed, lvl));
            last = lvl;
        }
    };
}

float peak = 0;
var sampleBuf = new float[8192];
for (int f = 0; f < frames; f++)
{
    foreach (var (frame, vk, down) in keyEvents)
        if (frame == f) machine.Keyboard.SetKey(vk, down);
    machine.RunFrame();
    while (machine.Sound.AvailableSamples > 0)
    {
        int n = machine.Sound.Read(sampleBuf.AsSpan(0, (int)Math.Min(sampleBuf.Length, machine.Sound.AvailableSamples)));
        for (int s = 0; s < n; s++)
            peak = Math.Max(peak, Math.Abs(sampleBuf[s]));
        if (n == 0) break;
    }
}
Console.WriteLine($"PC={machine.Cpu.Registers.PC:X4} soundPeak={peak:F3}");
Console.WriteLine($"TAPE pos={machine.DataRecorder.TapePosition} len={machine.DataRecorder.TapeLength} remote={machine.DataRecorder.IsRemote} playing={machine.DataRecorder.IsPlaying}");

foreach (var (addr, len) in dumps)
{
    Console.Write($"DUMP {addr:X4}:");
    for (int j = 0; j < len; j++)
        Console.Write($" {machine.Memory.Ram[addr + j]:X2}");
    Console.WriteLine();
}

// VRAM text (display codes -> ASCII, reverse of the monitor A2D map)
Console.WriteLine("TEXT:");
for (int y = 0; y < 25; y++)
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
    Console.WriteLine($"|{new string(line)}|");
}

if (ppm is not null)
{
    using var writer = new BinaryWriter(File.Create(ppm));
    writer.Write("P6\n320 200\n255\n"u8);
    var fb = machine.FrameBuffer;
    var palette = machine.Screen.Palette;
    for (var i = 0; i < fb.Length; i++)
    {
        var rgb = TextScreen.RgbColors[palette[fb[i]]];
        writer.Write((byte)(rgb >> 16 & 0xFF));
        writer.Write((byte)(rgb >> 8 & 0xFF));
        writer.Write((byte)(rgb & 0xFF));
    }
    Console.WriteLine($"PPM written: {ppm}");
}

if (savecap is not null)
{
    // Reconstruct the bit stream from WDATA high pulses.
    var bits = new List<int>();
    for (int i = 0; i + 1 < transitions.Count; i++)
    {
        if (transitions[i].level != 1) continue;
        long width = transitions[i + 1].t - transitions[i].t;
        bits.Add(width > 1300 ? 1 : 0);
    }
    Console.WriteLine($"SAVECAP: {bits.Count} bits captured");
    int pos = 0;
    int NextBit() => pos < bits.Count ? bits[pos++] : -1;
    int ReadByte()
    {
        int b;
        do { b = NextBit(); if (b < 0) return -1; } while (b == 0); // start bit
        int v = 0;
        for (int k = 0; k < 8; k++)
        {
            int bit = NextBit();
            if (bit < 0) return -1;
            v = (v << 1) | bit;
        }
        return v;
    }
    byte[] ReadBlock(int len)
    {
        var data = new byte[len];
        int sum = 0;
        for (int j = 0; j < len; j++)
        {
            int v = ReadByte();
            if (v < 0) throw new InvalidOperationException("stream ended mid-block");
            data[j] = (byte)v;
            for (int k = 0; k < 8; k++) sum += (v >> k) & 1;
        }
        int hi = ReadByte(), lo = ReadByte();
        int recv = (hi << 8) | lo;
        Console.WriteLine($"  block len={len} checksum recv={recv:X4} calc={sum:X4} {(recv == sum ? "OK" : "MISMATCH")}");
        return data;
    }
    void Sync()
    {
        // Mirror of the monitor RdSync: a run of >= 8 '1' bits, then a
        // '0', then skip '0's to the preamble-final '1'.
        int ones = 0, b;
        while (true)
        {
            b = NextBit();
            if (b < 0) throw new InvalidOperationException("sync A fail");
            if (b == 0) { ones = 0; continue; }
            if (++ones >= 8) break;
        }
        do { b = NextBit(); if (b < 0) throw new InvalidOperationException("sync W fail"); } while (b == 1);
        do { b = NextBit(); if (b < 0) throw new InvalidOperationException("sync B fail"); } while (b == 0);
    }
    try
    {
        Sync();                                   // SAVE1 preamble
        var info1 = ReadBlock(128);
        int b;
        do { b = NextBit(); if (b < 0) throw new InvalidOperationException("trailing fail"); } while (b == 1); // skip trailing '1's
        pos--;                                    // step back over the first '0'
        var info2 = ReadBlock(128);               // second copy (self-sync)
        Console.WriteLine($"  info copies identical: {info1.AsSpan().SequenceEqual(info2)}");
        Sync();                                   // SAVE2 preamble
        var data = ReadBlock(200);
        File.WriteAllBytes(savecap + "_info.bin", info1);
        File.WriteAllBytes(savecap + "_data.bin", data);
        Console.WriteLine($"  wrote {savecap}_info.bin / {savecap}_data.bin");
    }
    catch (Exception ex)
    {
        Console.WriteLine($"  DECODE ERROR: {ex.Message}");
    }
}
