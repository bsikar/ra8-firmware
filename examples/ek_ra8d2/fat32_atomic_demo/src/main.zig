//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone FAT32 AtomicFileWriter EIL/HIL demo (RA8FW-2665).

const std = @import("std");
const board = @import("ra8_board");
const comms = @import("fw_drv_comms");

const ok: u16 = 0;
const fsinfo_lead_sig: u32 = 0x4161_5252;
const fsinfo_struc_sig: u32 = 0x6141_7272;
const fsinfo_trail_sig: u32 = 0xAA55_0000;

const RamDisk = struct {
    sectors: [128][comms.SECTOR_SIZE]u8 = @splat(@splat(0)),
    sync_calls: u32 = 0,

    fn format(self: *RamDisk) void {
        @memset(std.mem.asBytes(&self.sectors), 0);
        self.sync_calls = 0;
        const total_sectors: u32 = self.sectors.len;
        const spc: u8 = 1;
        var bpb = &self.sectors[0];
        std.mem.writeInt(u16, bpb[11..13], 512, .little);
        bpb[13] = spc;
        std.mem.writeInt(u16, bpb[14..16], 2, .little);
        bpb[16] = 2;
        std.mem.writeInt(u32, bpb[32..36], total_sectors, .little);
        std.mem.writeInt(u32, bpb[36..40], 2, .little);
        std.mem.writeInt(u32, bpb[44..48], 2, .little);
        std.mem.writeInt(u16, bpb[48..50], 1, .little);
        bpb[510] = 0x55;
        bpb[511] = 0xAA;

        var fsi = &self.sectors[1];
        std.mem.writeInt(u32, fsi[0..4], fsinfo_lead_sig, .little);
        std.mem.writeInt(u32, fsi[484..488], fsinfo_struc_sig, .little);
        std.mem.writeInt(u32, fsi[488..492], total_sectors - 7, .little);
        std.mem.writeInt(u32, fsi[492..496], 3, .little);
        std.mem.writeInt(u32, fsi[508..512], fsinfo_trail_sig, .little);

        self.setFatBoth(0, 0x0FFF_FFF8);
        self.setFatBoth(1, 0x0FFF_FFFF);
        self.setFatBoth(2, 0x0FFF_FFFF);
    }

    fn setFatBoth(self: *RamDisk, cluster: u32, val: u32) void {
        const sec_off = (cluster * 4) / 512;
        const ent_off = (cluster * 4) % 512;
        std.mem.writeInt(u32, self.sectors[2 + sec_off][ent_off..][0..4], val, .little);
        std.mem.writeInt(u32, self.sectors[4 + sec_off][ent_off..][0..4], val, .little);
    }

    fn blockIo(self: *RamDisk) comms.BlockIo {
        return .{
            .ptr = @ptrCast(self),
            .isCardInserted = isInserted,
            .isWriteProtected = isWriteProtected,
            .readCidCsd = readCidCsd,
            .readSector = readSector,
            .writeSector = writeSector,
            .syncHardware = syncHardware,
        };
    }

    fn isInserted(_: *anyopaque) bool {
        return true;
    }
    fn isWriteProtected(_: *anyopaque) bool {
        return false;
    }
    fn readCidCsd(_: *anyopaque, cid: *[16]u8, csd: *[16]u8) comms.BusError!void {
        @memset(cid, 0);
        @memset(csd, 0);
    }
    fn readSector(raw: *anyopaque, lba: u32, out: *[comms.SECTOR_SIZE]u8) comms.BusError!void {
        const self: *RamDisk = @ptrCast(@alignCast(raw));
        if (lba >= self.sectors.len) return comms.BusError.OutOfRange;
        out.* = self.sectors[lba];
    }
    fn writeSector(raw: *anyopaque, lba: u32, data: *const [comms.SECTOR_SIZE]u8) comms.BusError!void {
        const self: *RamDisk = @ptrCast(@alignCast(raw));
        if (lba >= self.sectors.len) return comms.BusError.OutOfRange;
        self.sectors[lba] = data.*;
    }
    fn syncHardware(raw: *anyopaque) comms.BusError!void {
        const self: *RamDisk = @ptrCast(@alignCast(raw));
        self.sync_calls += 1;
    }
};

var g_disk: RamDisk = .{};

fn halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn runScenario() !void {
    g_disk.format();
    var vol = try comms.Fat32Volume.mount(g_disk.blockIo(), .{ .enforce_min_fat32_clusters = false });

    // 1. Atomic create
    const payload_v1 = "RA8D2-ATOMIC-V1-PAYLOAD";
    {
        var w = try comms.AtomicFileWriter.begin(&vol, "/", "BOOK01.TXT", 1);
        try w.write(payload_v1);
        const rec = try w.commit(.{ .verify_readback = true });
        if (rec.replaced_existing or rec.bytes_written != payload_v1.len) return error.UnexpectedReceipt;
    }

    // 2. Atomic overwrite & readback check
    const payload_v2 = "RA8D2-ATOMIC-V2-REPLACED-CONTENT";
    {
        var w = try comms.AtomicFileWriter.begin(&vol, "/", "BOOK01.TXT", 2);
        try w.write(payload_v2);
        const rec = try w.commit(.{ .verify_readback = true });
        if (!rec.replaced_existing or rec.bytes_written != payload_v2.len) return error.UnexpectedReceipt;
    }
    {
        var f = try vol.openFile("/BOOK01.TXT");
        var buf: [64]u8 = @splat(0);
        const n = try f.read(&buf);
        if (n != payload_v2.len or !std.mem.eql(u8, buf[0..n], payload_v2)) return error.ReadbackMismatch;
    }

    // 3. Simulated power loss mid-write -> remount + orphan cleanup
    {
        var torn = try comms.AtomicFileWriter.begin(&vol, "/", "BOOK01.TXT", 3);
        const partial: [600]u8 = @splat(0xCC);
        try torn.write(&partial);
    }
    vol = try comms.Fat32Volume.mount(g_disk.blockIo(), .{ .enforce_min_fat32_clusters = false });
    const reclaimed = try comms.fat32_atomic.cleanupOrphanTemps(&vol, "/");
    if (reclaimed < 1) return error.OrphanNotReclaimed;
    {
        var f = try vol.openFile("/BOOK01.TXT");
        var buf: [64]u8 = @splat(0);
        const n = try f.read(&buf);
        if (n != payload_v2.len or !std.mem.eql(u8, buf[0..n], payload_v2)) return error.OriginalCorrupted;
    }

    // 4. Create >32 directory entries to trigger FAT32 directory cluster extension
    var name_buf: [12]u8 = undefined;
    for (0..36) |idx| {
        const fname = std.fmt.bufPrint(&name_buf, "F{d:0>2}.TXT", .{idx}) catch return error.FormatFailed;
        var w = try comms.AtomicFileWriter.begin(&vol, "/", fname, @intCast(10 + idx));
        try w.write("OK");
        _ = try w.commit(.{ .verify_readback = true });
    }
    {
        var f = try vol.openFile("/F35.TXT");
        var buf: [8]u8 = @splat(0);
        const n = try f.read(&buf);
        if (n != 2 or !std.mem.eql(u8, buf[0..2], "OK")) return error.DirExtendVerifyFailed;
    }
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = 115200,
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates: board.bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    if (board.bringup.run(&bcfg, &rates) != ok) halt();

    runScenario() catch {
        _ = board.console.write("fat32_atomic_demo: FAIL\r\n");
        halt();
    };
    _ = board.console.write("fat32_atomic_demo: ALL PASS (create+overwrite+powerloss+dir36)\r\n");
    halt();
}
