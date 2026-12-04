using System;
using System.Buffers.Binary;
using System.IO;
using System.Text;
using Mz1500.Core.Machine;
using Mz1500.Core.Storage;

// Logical 2D image (40 cyl * 2 sides * 16 sectors * 256 bytes).
var raw = new byte[40 * 2 * 16 * 256];
raw[0x00] = 0x03;
Encoding.ASCII.GetBytes("IPLPRO").CopyTo(raw, 0x01);
Encoding.ASCII.GetBytes("FDTEST\r").CopyTo(raw, 0x07);
BinaryPrimitives.WriteUInt16LittleEndian(raw.AsSpan(0x14, 2), 0x0100); // size 256
BinaryPrimitives.WriteUInt16LittleEndian(raw.AsSpan(0x16, 2), 0x1200); // load
BinaryPrimitives.WriteUInt16LittleEndian(raw.AsSpan(0x18, 2), 0x1200); // exec
BinaryPrimitives.WriteUInt16LittleEndian(raw.AsSpan(0x1E, 2), 1);      // start logical sector

// Payload at logical sector 1: write 'A'->VRAM0, 'B'->VRAM1, 0x42->RAM $2000, loop
var body = new byte[] {
    0x3E,0x01, 0x32,0x00,0xD0, 0x3E,0x02, 0x32,0x01,0xD0,
    0x3E,0x42, 0x32,0x00,0x20, 0x18,0xFE };
body.CopyTo(raw, 1 * 256);

for (var i = 0; i < raw.Length; i++) raw[i] = (byte)~raw[i];

var d88 = new FloppyDiskImage { DriveType = FloppyMediaType.Media2D };
if (!d88.Open(FloppyDiskImage.CreateBlankD88Bytes(FloppyMediaType.Media2D, "FDTEST"), ".d88"))
{ Console.WriteLine("D88 open failed"); return; }
for (var c = 0; c < 40; c++)
for (var h = 0; h < 2; h++)
{
    d88.FormatTrack(c, h);
    var logicalTrack = c * 2 + (1 - h);
    for (var s = 0; s < 16; s++)
    {
        d88.InsertSector((byte)c, (byte)h, (byte)(s + 1), 1, false, false, 0xFF, 256);
        var src = (logicalTrack * 16 + s) * 256;
        for (var b = 0; b < 256; b++) d88.WriteSectorByte(b, raw[src + b]);
    }
}
d88.SyncBuffer();
var d88Bytes = d88.ToD88Bytes();

string? romsDir = args.Length >= 2 && args[0] == "--roms" ? args[1] : (args.Length >= 1 && !args[0].StartsWith('-') ? args[0] : null);
if (string.IsNullOrWhiteSpace(romsDir))
{
    var dir = new DirectoryInfo(AppContext.BaseDirectory);
    while (dir is not null && !Directory.Exists(Path.Combine(dir.FullName, "roms")))
        dir = dir.Parent;
    romsDir = dir is not null ? Path.Combine(dir.FullName, "roms") : Path.GetFullPath("roms");
}

var machine = new Mz1500Machine();
machine.LoadRoms(romsDir);
if (!machine.FloppyController.OpenDisk(0, d88Bytes, ".d88"))
{ Console.WriteLine("FD insert failed"); return; }
machine.Reset();
machine.Memory.WriteWatch = (address, value) =>
{
    if (address == 0x11EE)
        Console.WriteLine($"f{machine.FrameCount}: ERRCODE={value:X2} PC={machine.Cpu.Registers.PC:X4}");
    if (address == 0x11D3)
        Console.WriteLine($"f{machine.FrameCount}: FDCYL={value:X2} PC={machine.Cpu.Registers.PC:X4}");
    if (address == 0xC000)
        Console.WriteLine($"f{machine.FrameCount}: FDSEC[0]={value:X2} PC={machine.Cpu.Registers.PC:X4}");
};

var bootedAt = -1;
for (var frame = 0; frame < 900; frame++)
{
    machine.RunFrame();
    if (machine.Memory.Read(0x2000) == 0x42) { bootedAt = frame; break; }
}
Console.WriteLine($"bootedAt frame: {bootedAt}");
var nz = 0; for (var i = 0; i < 256; i++) if (machine.Memory.Ram[0xC000 + i] != 0) nz++;
Console.WriteLine($"FDSEC nonzero bytes: {nz}, first16: {Convert.ToHexString(machine.Memory.Ram.AsSpan(0xC000, 16))}");
Console.WriteLine($"RAM[2000]={machine.Memory.Read(0x2000):X2} PC={machine.Cpu.Registers.PC:X4}");
Console.WriteLine($"VRAM[0]={machine.Memory.Vram[0]:X2} VRAM[1]={machine.Memory.Vram[1]:X2} (expect 01 02)");
var sb = new StringBuilder();
for (var r = 0; r < 6; r++)
{
    for (var col = 0; col < 40; col++)
    {
        var code = machine.Memory.Vram[r * 40 + col];
        sb.Append(code is >= 0x01 and <= 0x1A ? (char)('A' + code - 1) : code is >= 0x20 and <= 0x29 ? (char)('0' + code - 0x20) : '.');
    }
    sb.Append('\n');
}
Console.WriteLine(sb.ToString());
