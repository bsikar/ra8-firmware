//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MRAM IRQ, range and status logic (RA8FW-754 follow-on, RA8FW-758): the
//! IRQ source to enable-bit map, the ISR dispatch order, the code-region
//! range check, blank-check regions and the status decode (HUM Ch 59).
//! Register access goes through a `hw` value keyed by MRMS offset.

pub const base: usize = 0x4013C000;

pub const off = struct {
    pub const mrcraeint: u16 = 0x0014;
    pub const mrcraes: u16 = 0x0018;
    pub const mrcrtea: u16 = 0x001C;
    pub const mrcrdea: u16 = 0x0020;
    pub const mreraint: u16 = 0x0034;
    pub const mreraes: u16 = 0x0038;
    pub const mrertea: u16 = 0x003C;
    pub const mrerdea: u16 = 0x0040;
    pub const mastat: u16 = 0x2010;
    pub const mpaeint: u16 = 0x2014;
    pub const mrdyie: u16 = 0x2018;
    pub const mstatr: u16 = 0x2080;
    pub const mentryr: u16 = 0x2084;
    pub const mrcbprot0: u16 = 0x3008;
    pub const mrcbprot1: u16 = 0x300C;
    pub const mrcps: u16 = 0x3010;
    pub const mrcpaeint: u16 = 0x3014;
    pub const mrcpea: u16 = 0x3018;
};

pub const src = struct {
    pub const code_ecc_ted: u8 = 0;
    pub const code_ecc_dec: u8 = 1;
    pub const extra_ecc_ted: u8 = 2;
    pub const extra_ecc_dec: u8 = 3;
    pub const program_err: u8 = 4;
    pub const extra_err: u8 = 5;
    pub const extra_cmdlk: u8 = 6;
    pub const extra_ready: u8 = 7;
    pub const count: u8 = 8;
};

pub const block_size: u32 = 32;
pub const write_size: u32 = 32;
pub const code_start: u64 = 0x02000000;
pub const code_size: u64 = 0x00100000;
pub const extra_start: u64 = 0x02E07600;
pub const extra_size: u64 = 0x00010400;
pub const ofs_start: u64 = 0x02C9F000;
pub const ofs_size: u64 = 0x00001000;
pub const mrcps_errors: u8 = 0x03;

/// ra8_flash_isr_event_t.
pub const Event = extern struct {
    src: u8 = 0,
    fault_addr: u32 = 0,
    status_word: u32 = 0,
    user_ctx: ?*anyopaque = null,
};

/// ra8_flash_status_t: seven flags.
pub const Status = extern struct {
    programming_busy: bool = false,
    erase_busy: bool = false,
    illegal_command: bool = false,
    voltage_error: bool = false,
    sector_protected: bool = false,
    program_error: bool = false,
    ecc_error: bool = false,
};

comptime {
    if (@offsetOf(Event, "fault_addr") != 4 or @offsetOf(Event, "status_word") != 8) @compileError("ra8_flash_isr_event_t layout");
    if (@sizeOf(Status) != 7) @compileError("ra8_flash_status_t layout");
}

const Rmw = struct { reg: u16, bit: u8 };

fn rmwTarget(s: u8) ?Rmw {
    return switch (s) {
        src.code_ecc_ted => .{ .reg = off.mrcraeint, .bit = 0x02 },
        src.code_ecc_dec => .{ .reg = off.mrcraeint, .bit = 0x01 },
        src.extra_ecc_ted => .{ .reg = off.mreraint, .bit = 0x02 },
        src.extra_ecc_dec => .{ .reg = off.mreraint, .bit = 0x01 },
        src.extra_err => .{ .reg = off.mpaeint, .bit = 0x08 },
        src.extra_cmdlk => .{ .reg = off.mpaeint, .bit = 0x10 },
        else => null,
    };
}

/// ECC and extra-area error sources read-modify-write one bit; the program
/// error and ready enables are whole-register writes. False for a bad src.
pub fn setIrq(hw: anytype, s: u8, enable: bool) bool {
    if (rmwTarget(s)) |t| {
        const v = hw.read8(t.reg);
        hw.write8(t.reg, if (enable) v | t.bit else v & ~t.bit);
        return true;
    }
    switch (s) {
        src.program_err => hw.write8(off.mrcpaeint, if (enable) 0x80 else 0),
        src.extra_ready => hw.write8(off.mrdyie, if (enable) 0x01 else 0),
        else => return false,
    }
    return true;
}

fn dispatchEcc(hw: anytype, sink: anytype, status_off: u16, ted_off: u16, dec_off: u16, ted: u8, dec: u8) u32 {
    var n: u32 = 0;
    const status = hw.read8(status_off);
    if (status & 0x02 != 0) {
        sink.deliver(ted, hw.read32(ted_off), status);
        n += 1;
    }
    if (status & 0x01 != 0) {
        sink.deliver(dec, hw.read32(dec_off), status);
        n += 1;
    }
    if (status != 0) hw.write8(status_off, 0);
    return n;
}

/// Code ECC, extra ECC, program error (MRCPS errors written back; `ram_w1c`
/// also clears them for host RAM), MASTAT MREAE/CMDLK, then MSTATR MRDY.
pub fn dispatch(hw: anytype, sink: anytype, ram_w1c: bool) u32 {
    var n = dispatchEcc(hw, sink, off.mrcraes, off.mrcrtea, off.mrcrdea, src.code_ecc_ted, src.code_ecc_dec);
    n += dispatchEcc(hw, sink, off.mreraes, off.mrertea, off.mrerdea, src.extra_ecc_ted, src.extra_ecc_dec);
    const mrcps = hw.read8(off.mrcps);
    if (mrcps & mrcps_errors != 0) {
        sink.deliver(src.program_err, hw.read32(off.mrcpea), mrcps);
        hw.write8(off.mrcps, mrcps_errors);
        if (ram_w1c) hw.write8(off.mrcps, hw.read8(off.mrcps) & ~mrcps_errors);
        n += 1;
    }
    const mastat = hw.read8(off.mastat);
    if (mastat & 0x08 != 0) {
        sink.deliver(src.extra_err, 0, mastat);
        n += 1;
    }
    if (mastat & 0x10 != 0) {
        sink.deliver(src.extra_cmdlk, 0, mastat);
        n += 1;
    }
    const mstatr = hw.read32(off.mstatr);
    if (mstatr & 0x8000 != 0) {
        sink.deliver(src.extra_ready, 0, mstatr);
        n += 1;
    }
    return n;
}

/// Block aligned and fully inside the code region (window checked apart).
pub fn codeRangeOk(address: usize, total_len: u64) bool {
    if (address & (block_size - 1) != 0) return false;
    const end = code_start + code_size;
    if (@as(u64, address) < code_start or @as(u64, address) > end) return false;
    return total_len <= end - @as(u64, address);
}

fn within(address: usize, len: u32, start: u64, size: u64) bool {
    const end = start + size;
    return @as(u64, address) >= start and @as(u64, address) <= end and @as(u64, len) <= end - @as(u64, address);
}

/// Blank checks may read the code, extra or OFS regions.
pub fn blankRegionOk(address: usize, len: u32) bool {
    return within(address, len, code_start, code_size) or
        within(address, len, extra_start, extra_size) or
        within(address, len, ofs_start, ofs_size);
}

pub fn decodeStatus(mrcps: u8, mastat: u8, mentryr: u16, mstatr: u32, prot0: u16, prot1: u16) Status {
    const busy = (mrcps & 0x80 != 0) or (mentryr & 0x0080 != 0);
    return .{
        .programming_busy = busy,
        .erase_busy = busy,
        .illegal_command = (mastat & 0x10 != 0) or (mstatr & 0x0080_0000 != 0),
        .voltage_error = mstatr & 0x0010_0000 != 0,
        .sector_protected = (prot0 & 1 == 0) or (prot1 & 1 == 0),
        .program_error = mrcps & 0x01 != 0,
        .ecc_error = mrcps & 0x02 != 0,
    };
}

const std = @import("std");
const fi = @This();

const Regs = struct {
    mem: [0x3100]u8 = @splat(0),
    pub fn read8(self: *Regs, o: u16) u8 {
        return self.mem[o];
    }
    pub fn write8(self: *Regs, o: u16, v: u8) void {
        self.mem[o] = v;
    }
    pub fn read32(self: *Regs, o: u16) u32 {
        return std.mem.readInt(u32, self.mem[o..][0..4], .little);
    }
    pub fn put32(self: *Regs, o: u16, v: u32) void {
        std.mem.writeInt(u32, self.mem[o..][0..4], v, .little);
    }
};

const Sink = struct {
    srcs: [8]u8 = undefined,
    addrs: [8]u32 = undefined,
    words: [8]u32 = undefined,
    n: usize = 0,
    pub fn deliver(self: *Sink, s: u8, fault_addr: u32, status_word: u32) void {
        self.srcs[self.n] = s;
        self.addrs[self.n] = fault_addr;
        self.words[self.n] = status_word;
        self.n += 1;
    }
};

test "ECC and extra error sources toggle one bit and keep the rest" {
    var r = Regs{};
    r.mem[fi.off.mrcraeint] = 0x40;
    try std.testing.expect(fi.setIrq(&r, fi.src.code_ecc_ted, true));
    try std.testing.expect(fi.setIrq(&r, fi.src.code_ecc_dec, true));
    try std.testing.expectEqual(@as(u8, 0x43), r.mem[fi.off.mrcraeint]);
    try std.testing.expect(fi.setIrq(&r, fi.src.code_ecc_ted, false));
    try std.testing.expectEqual(@as(u8, 0x41), r.mem[fi.off.mrcraeint]);
    try std.testing.expect(fi.setIrq(&r, fi.src.extra_ecc_ted, true));
    try std.testing.expectEqual(@as(u8, 0x02), r.mem[fi.off.mreraint]);
    try std.testing.expect(fi.setIrq(&r, fi.src.extra_err, true));
    try std.testing.expect(fi.setIrq(&r, fi.src.extra_cmdlk, true));
    try std.testing.expectEqual(@as(u8, 0x18), r.mem[fi.off.mpaeint]);
}

test "program error and ready enables are whole-register writes" {
    var r = Regs{};
    r.mem[fi.off.mrcpaeint] = 0x7F;
    try std.testing.expect(fi.setIrq(&r, fi.src.program_err, true));
    try std.testing.expectEqual(@as(u8, 0x80), r.mem[fi.off.mrcpaeint]);
    try std.testing.expect(fi.setIrq(&r, fi.src.extra_ready, true));
    try std.testing.expectEqual(@as(u8, 0x01), r.mem[fi.off.mrdyie]);
    try std.testing.expect(fi.setIrq(&r, fi.src.extra_ready, false));
    try std.testing.expectEqual(@as(u8, 0x00), r.mem[fi.off.mrdyie]);
    try std.testing.expect(!fi.setIrq(&r, fi.src.count, true));
}

test "dispatch delivers in order and clears what it handled" {
    var r = Regs{};
    var s = Sink{};
    r.mem[fi.off.mrcraes] = 0x03;
    r.put32(fi.off.mrcrtea, 0x0200_1000);
    r.put32(fi.off.mrcrdea, 0x0200_2000);
    r.mem[fi.off.mreraes] = 0x01;
    r.put32(fi.off.mrerdea, 0x02E0_7700);
    r.mem[fi.off.mrcps] = 0x81;
    r.put32(fi.off.mrcpea, 0x0200_0040);
    r.mem[fi.off.mastat] = 0x18;
    r.put32(fi.off.mstatr, 0x8000);
    try std.testing.expectEqual(@as(u32, 7), fi.dispatch(&r, &s, true));
    const want = [_]u8{ 0, 1, 3, 4, 5, 6, 7 };
    try std.testing.expectEqualSlices(u8, &want, s.srcs[0..7]);
    try std.testing.expectEqual(@as(u32, 0x0200_1000), s.addrs[0]);
    try std.testing.expectEqual(@as(u32, 0x0200_2000), s.addrs[1]);
    try std.testing.expectEqual(@as(u32, 0x02E0_7700), s.addrs[2]);
    try std.testing.expectEqual(@as(u32, 0x81), s.words[3]);
    try std.testing.expectEqual(@as(u32, 0), s.addrs[4]);
    try std.testing.expectEqual(@as(u32, 0x8000), s.words[6]);
    try std.testing.expectEqual(@as(u8, 0), r.mem[fi.off.mrcraes]);
    try std.testing.expectEqual(@as(u8, 0), r.mem[fi.off.mreraes]);
    try std.testing.expectEqual(@as(u8, 0), r.mem[fi.off.mrcps]);
}

test "dispatch with nothing pending delivers nothing" {
    var r = Regs{};
    var s = Sink{};
    try std.testing.expectEqual(@as(u32, 0), fi.dispatch(&r, &s, false));
    r.mem[fi.off.mrcps] = 0x80;
    try std.testing.expectEqual(@as(u32, 0), fi.dispatch(&r, &s, false));
    try std.testing.expectEqual(@as(u8, 0x80), r.mem[fi.off.mrcps]);
}

test "code range must be aligned and inside the 1 MiB code region" {
    try std.testing.expect(fi.codeRangeOk(0x0200_0000, 32));
    try std.testing.expect(fi.codeRangeOk(0x020F_FFE0, 32));
    try std.testing.expect(!fi.codeRangeOk(0x020F_FFE0, 64));
    try std.testing.expect(!fi.codeRangeOk(0x0200_0010, 32));
    try std.testing.expect(!fi.codeRangeOk(0x01FF_FFE0, 32));
}

test "blank checks accept code, extra and OFS only" {
    try std.testing.expect(fi.blankRegionOk(0x0200_0000, 1));
    try std.testing.expect(fi.blankRegionOk(0x02E0_7600, 0x10400));
    try std.testing.expect(!fi.blankRegionOk(0x02E0_7600, 0x10401));
    try std.testing.expect(fi.blankRegionOk(0x02C9_FFFF, 1));
    try std.testing.expect(!fi.blankRegionOk(0x02CA_0000, 1));
    try std.testing.expect(!fi.blankRegionOk(0x2000_0000, 4));
}

test "status decode" {
    const idle = fi.decodeStatus(0, 0, 0, 0, 1, 1);
    try std.testing.expect(!idle.programming_busy and !idle.erase_busy and !idle.sector_protected);
    const s = fi.decodeStatus(0x83, 0x10, 0, 0x0010_0000, 0, 1);
    try std.testing.expect(s.programming_busy and s.erase_busy and s.illegal_command);
    try std.testing.expect(s.voltage_error and s.sector_protected and s.program_error and s.ecc_error);
    try std.testing.expect(fi.decodeStatus(0, 0, 0x0080, 0x0080_0000, 1, 1).illegal_command);
    try std.testing.expect(fi.decodeStatus(0, 0, 0x0080, 0, 1, 1).erase_busy);
}

test "codeRangeOk and blankRegionOk reject overflowing lengths without trapping" {
    try std.testing.expect(!fi.codeRangeOk(0x0200_0000, std.math.maxInt(u64)));
    try std.testing.expect(!fi.codeRangeOk(0x0200_0000, std.math.maxInt(u64) - 0x0200_0000 + 1));
    try std.testing.expect(!fi.blankRegionOk(std.math.maxInt(usize) - 8, 32));
}
