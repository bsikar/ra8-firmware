//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Physical HIL verification firmware for FAT32 AtomicFileWriter + fw_secure_app vault (RA8FW-2666).

const std = @import("std");
const board = @import("ra8_board");
const comms = @import("fw_drv_comms");
const sec_app = @import("fw_secure_app");

const vault = sec_app.vault;
const Err = sec_app.vocab.Err;
const ok: u16 = 0;

const HilRamDisk = struct {
    sectors: [96][comms.SECTOR_SIZE]u8 = @splat(@splat(0)),
    fn format(self: *HilRamDisk) void {
        @memset(std.mem.asBytes(&self.sectors), 0);
        const total: u32 = self.sectors.len;
        var bpb = &self.sectors[0];
        std.mem.writeInt(u16, bpb[11..13], 512, .little);
        bpb[13] = 1;
        std.mem.writeInt(u16, bpb[14..16], 2, .little);
        bpb[16] = 2;
        std.mem.writeInt(u32, bpb[32..36], total, .little);
        std.mem.writeInt(u32, bpb[36..40], 2, .little);
        std.mem.writeInt(u32, bpb[44..48], 2, .little);
        std.mem.writeInt(u16, bpb[48..50], 1, .little);
        bpb[510] = 0x55;
        bpb[511] = 0xAA;
        var fsi = &self.sectors[1];
        std.mem.writeInt(u32, fsi[0..4], 0x4161_5252, .little);
        std.mem.writeInt(u32, fsi[484..488], 0x6141_7272, .little);
        std.mem.writeInt(u32, fsi[488..492], total - 7, .little);
        std.mem.writeInt(u32, fsi[492..496], 3, .little);
        std.mem.writeInt(u32, fsi[508..512], 0xAA55_0000, .little);
        self.setFat(0, 0x0FFF_FFF8);
        self.setFat(1, 0x0FFF_FFFF);
        self.setFat(2, 0x0FFF_FFFF);
    }
    fn setFat(self: *HilRamDisk, c: u32, v: u32) void {
        const s = (c * 4) / 512;
        const o = (c * 4) % 512;
        std.mem.writeInt(u32, self.sectors[2 + s][o..][0..4], v, .little);
        std.mem.writeInt(u32, self.sectors[4 + s][o..][0..4], v, .little);
    }
    fn io(self: *HilRamDisk) comms.BlockIo {
        return .{
            .ptr = @ptrCast(self),
            .isCardInserted = isIns,
            .isWriteProtected = isWp,
            .readCidCsd = readId,
            .readSector = readSec,
            .writeSector = writeSec,
            .syncHardware = syncHw,
        };
    }
    fn isIns(_: *anyopaque) bool {
        return true;
    }
    fn isWp(_: *anyopaque) bool {
        return false;
    }
    fn readId(_: *anyopaque, c: *[16]u8, d: *[16]u8) comms.BusError!void {
        @memset(c, 0);
        @memset(d, 0);
    }
    fn readSec(raw: *anyopaque, lba: u32, out: *[comms.SECTOR_SIZE]u8) comms.BusError!void {
        const self: *HilRamDisk = @ptrCast(@alignCast(raw));
        if (lba >= self.sectors.len) return comms.BusError.OutOfRange;
        out.* = self.sectors[lba];
    }
    fn writeSec(raw: *anyopaque, lba: u32, data: *const [comms.SECTOR_SIZE]u8) comms.BusError!void {
        const self: *HilRamDisk = @ptrCast(@alignCast(raw));
        if (lba >= self.sectors.len) return comms.BusError.OutOfRange;
        self.sectors[lba] = data.*;
    }
    fn syncHw(_: *anyopaque) comms.BusError!void {}
};

const HilMram = struct {
    data: [vault.StorageLayout.image_bytes]u8 = @splat(0xFF),
    has_data: bool = false,
    key: [32]u8 = @splat(0x5C),
    fn read(ctx: ?*anyopaque, dst: []u8) Err {
        const self: *HilMram = @ptrCast(@alignCast(ctx.?));
        if (!self.has_data) return .no_data;
        @memcpy(dst, &self.data);
        return .ok;
    }
    fn write(ctx: ?*anyopaque, src: []const u8) Err {
        const self: *HilMram = @ptrCast(@alignCast(ctx.?));
        @memcpy(&self.data, src);
        self.has_data = true;
        return .ok;
    }
    fn erase(ctx: ?*anyopaque) Err {
        const self: *HilMram = @ptrCast(@alignCast(ctx.?));
        @memset(&self.data, 0xFF);
        self.has_data = false;
        return .ok;
    }
    fn wrap(ctx: ?*anyopaque, dom: u16, plain: *const [32]u8, out: *[48]u8) Err {
        const self: *HilMram = @ptrCast(@alignCast(ctx.?));
        for (0..32) |i| out[i] = plain[i] ^ self.key[i] ^ @as(u8, @truncate(dom)) ^ @as(u8, @intCast(i));
        var h = std.crypto.hash.sha2.Sha256.init(.{});
        h.update(&self.key);
        h.update(std.mem.asBytes(&dom));
        h.update(out[0..32]);
        var tag: [32]u8 = undefined;
        h.final(&tag);
        @memcpy(out[32..48], tag[0..16]);
        return .ok;
    }
    fn unwrap(ctx: ?*anyopaque, dom: u16, in: *const [48]u8, plain: *[32]u8) Err {
        const self: *HilMram = @ptrCast(@alignCast(ctx.?));
        var h = std.crypto.hash.sha2.Sha256.init(.{});
        h.update(&self.key);
        h.update(std.mem.asBytes(&dom));
        h.update(in[0..32]);
        var tag: [32]u8 = undefined;
        h.final(&tag);
        if (!std.crypto.timing_safe.eql([16]u8, tag[0..16].*, in[32..48].*)) return .invalid_arg;
        for (0..32) |i| plain[i] = in[i] ^ self.key[i] ^ @as(u8, @truncate(dom)) ^ @as(u8, @intCast(i));
        return .ok;
    }
    fn backend(self: *HilMram) vault.StorageBackend {
        return .{ .read = read, .write = write, .erase = erase, .wrap = wrap, .unwrap = unwrap, .ctx = self };
    }
};

var g_disk: HilRamDisk = .{};
var g_mram: HilMram = .{};

fn halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn verifyFat32() bool {
    g_disk.format();
    var vol = comms.Fat32Volume.mount(g_disk.io(), .{ .enforce_min_fat32_clusters = false }) catch return false;
    var w1 = comms.AtomicFileWriter.begin(&vol, "/", "HIL.DAT", 1) catch return false;
    w1.write("HIL-V1") catch return false;
    _ = w1.commit(.{ .verify_readback = true }) catch return false;

    var torn = comms.AtomicFileWriter.begin(&vol, "/", "HIL.DAT", 2) catch return false;
    torn.write("TORN-WRITE") catch return false;

    vol = comms.Fat32Volume.mount(g_disk.io(), .{ .enforce_min_fat32_clusters = false }) catch return false;
    const cleaned = comms.fat32_atomic.cleanupOrphanTemps(&vol, "/") catch return false;
    if (cleaned < 1) return false;

    var f = vol.openFile("/HIL.DAT") catch return false;
    var buf: [16]u8 = @splat(0);
    const n = f.read(&buf) catch return false;
    return n == 6 and std.mem.eql(u8, buf[0..6], "HIL-V1");
}

fn verifyVault() bool {
    vault.unregisterBackend();
    g_mram = .{};
    if (vault.registerBackend(g_mram.backend()) != .ok) return false;
    const k: [32]u8 = @splat(0x73);
    const c: [32]u8 = @splat(0x2A);
    if (vault.store(1, &k) != .ok) return false;
    var d1: [32]u8 = undefined;
    if (vault.sha256XorChallenge(1, &c, &d1) != .ok) return false;

    vault.unregisterBackend();
    if (vault.registerBackend(g_mram.backend()) != .ok) return false;
    if (vault.loadFromStorage() != .ok) return false;
    var d2: [32]u8 = undefined;
    if (vault.sha256XorChallenge(1, &c, &d2) != .ok) return false;
    if (!std.mem.eql(u8, &d1, &d2)) return false;

    g_mram.data[vault.StorageLayout.header_bytes] ^= 0x80;
    const tamper_rejected = vault.loadFromStorage() == .invalid_state;
    _ = vault.init();
    vault.unregisterBackend();
    return tamper_rejected;
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = 115200,
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates: board.bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    if (board.bringup.run(&bcfg, &rates) != ok) halt();

    const fat_ok = verifyFat32();
    const vault_ok = verifyVault();
    _ = board.console.write(if (fat_ok) "sprint4_storage_vault_hil: fat32=PASS\r\n" else "sprint4_storage_vault_hil: fat32=FAIL\r\n");
    _ = board.console.write(if (vault_ok) "sprint4_storage_vault_hil: vault=PASS\r\n" else "sprint4_storage_vault_hil: vault=FAIL\r\n");
    if (fat_ok and vault_ok) {
        _ = board.console.write("sprint4_storage_vault_hil: ALL PASS\r\n");
    } else {
        _ = board.console.write("sprint4_storage_vault_hil: FAIL\r\n");
    }
    halt();
}
