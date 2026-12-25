//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MAX17048 fuel gauge over the injected I2C transfer seam
//! (RA8FW-553). Register map from
//! `ra8_fuelgauge_max17048` registers.

/// ra8_err_t values this driver returns. Non-exhaustive so a bus
/// callback's own code passes through unchanged.
pub const Status = enum(u16) {
    ok = 0,
    invalid_arg = 0x103,
    not_initialized = 0x10F,
    hw_not_ready = 0x202,
    null_ptr = 0x504,
    _,
};

const reg_vcell: u8 = 0x02;
const reg_soc: u8 = 0x04;
const reg_version: u8 = 0x08;
const reg_crate: u8 = 0x16;
const default_addr_7b: u8 = 0x36;

const probe_dead: u16 = 0x0000;
const probe_float: u16 = 0xFFFF;

/// `ra8_i2c_bus_ops_t`.
pub const BusOps = extern struct {
    write: ?*const fn (?*anyopaque, u8, [*]const u8, u32, bool) callconv(.c) u16 = null,
    read: ?*const fn (?*anyopaque, u8, [*]u8, u32) callconv(.c) u16 = null,
    transfer: ?*const fn (?*anyopaque, u8, [*]const u8, u32, [*]u8, u32) callconv(.c) u16 = null,
    ctx: ?*anyopaque = null,
};

/// `ra8_fuelgauge_cfg_t`.
pub const Cfg = extern struct { bus: BusOps, target_7b: u8 };

/// `ra8_fuelgauge_state_t`.
pub const State = extern struct { vcell_mv: u16, crate_raw: i16, soc_pct: u8, charging: bool };

/// `ra8_fuelgauge_t`.
pub const Handle = extern struct { bus: BusOps = .{}, target_7b: u8 = 0, opened: bool = false };

comptime {
    const ptr = @sizeOf(usize);
    if (@sizeOf(BusOps) != 4 * ptr) @compileError("BusOps layout");
    if (@sizeOf(State) != 6) @compileError("State layout");
    if (@offsetOf(Handle, "opened") != 4 * ptr + 1) @compileError("Handle layout");
}

/// VCELL LSB is 78.125 uV, so mV = raw * 5 / 64.
pub fn vcellMv(raw: u16) u16 {
    return @intCast(@as(u32, raw) * 5 / 64);
}

/// SOC's high byte is the integer percent.
pub fn socPct(raw: u16) u8 {
    return @truncate(raw >> 8);
}

pub fn decode(vcell: u16, soc: u16, crate: u16) State {
    const signed: i16 = @bitCast(crate);
    return .{ .vcell_mv = vcellMv(vcell), .crate_raw = signed, .soc_pct = socPct(soc), .charging = signed >= 0 };
}

/// One big-endian 16-bit register read through `transfer`.
fn readReg16(bus: *const BusOps, addr: u8, reg: u8, out: *u16) Status {
    const xfer = bus.transfer orelse return .invalid_arg;
    var ptr = [1]u8{reg};
    var raw = [2]u8{ 0, 0 };
    const code: Status = @fromBackingInt(@intCast(xfer(bus.ctx, addr, &ptr, 1, &raw, 2)));
    if (code != .ok) return code;
    out.* = (@as(u16, raw[0]) << 8) | raw[1];
    return .ok;
}

/// Probe VERSION and latch the seam (ra8_fuelgauge_open after null checks).
pub fn open(fg: *Handle, cfg: *const Cfg) Status {
    if (cfg.bus.transfer == null) return .invalid_arg;
    var version: u16 = 0;
    const code = readReg16(&cfg.bus, cfg.target_7b, reg_version, &version);
    if (code != .ok) return code;
    if (version == probe_dead or version == probe_float) return .hw_not_ready;
    fg.* = .{ .bus = cfg.bus, .target_7b = cfg.target_7b, .opened = true };
    return .ok;
}

/// VCELL, SOC and CRATE, decoded (ra8_fuelgauge_read after null checks).
pub fn read(fg: *const Handle, out: *State) Status {
    if (!fg.opened) return .not_initialized;
    var raw = [3]u16{ 0, 0, 0 };
    for ([_]u8{ reg_vcell, reg_soc, reg_crate }, &raw) |reg, *slot| {
        const code = readReg16(&fg.bus, fg.target_7b, reg, slot);
        if (code != .ok) return code;
    }
    out.* = decode(raw[0], raw[1], raw[2]);
    return .ok;
}

/// Zero the handle (ra8_fuelgauge_close after null checks).
pub fn close(fg: *Handle) Status {
    if (!fg.opened) return .not_initialized;
    fg.* = .{};
    return .ok;
}

const std = @import("std");
const test_sut = @This();

/// Fake MAX17048: 256 big-endian registers, an optional failing register.
const Chip = struct {
    regs: [256]u16 = @splat(0),
    fail_reg: ?u8 = null,
    fail_code: u16 = 0x205,
    last_addr: u8 = 0,
    reads: u32 = 0,

    fn transfer(ctx: ?*anyopaque, addr: u8, wr: [*]const u8, wr_len: u32, rd: [*]u8, rd_len: u32) callconv(.c) u16 {
        const chip: *Chip = @ptrCast(@alignCast(ctx.?));
        if (wr_len != 1 or rd_len != 2) return 0x103;
        chip.last_addr = addr;
        chip.reads += 1;
        if (chip.fail_reg == wr[0]) return chip.fail_code;
        rd[0] = @truncate(chip.regs[wr[0]] >> 8);
        rd[1] = @truncate(chip.regs[wr[0]]);
        return 0;
    }

    fn cfg(chip: *Chip) test_sut.Cfg {
        return .{ .bus = .{ .transfer = transfer, .ctx = chip }, .target_7b = test_sut.default_addr_7b };
    }
};

test "decode scales VCELL, takes the SOC high byte and signs CRATE" {
    const s = test_sut.decode(0xC800, 0x5A80, 0xFFF0);
    try std.testing.expectEqual(@as(u16, 4000), s.vcell_mv);
    try std.testing.expectEqual(@as(u8, 90), s.soc_pct);
    try std.testing.expectEqual(@as(i16, -16), s.crate_raw);
    try std.testing.expect(!s.charging);
    try std.testing.expect(test_sut.decode(0, 0, 0).charging);
}

test "open probes VERSION at the configured address and latches the handle" {
    var chip: Chip = .{};
    chip.regs[test_sut.reg_version] = 0x0012;
    const c = chip.cfg();
    var h: test_sut.Handle = .{};
    try std.testing.expectEqual(test_sut.Status.ok, test_sut.open(&h, &c));
    try std.testing.expect(h.opened);
    try std.testing.expectEqual(@as(u8, 0x36), chip.last_addr);
    try std.testing.expectEqual(@as(u8, 0x36), h.target_7b);
}

test "open rejects a missing transfer, a stuck bus and passes bus errors through" {
    var chip: Chip = .{};
    var h: test_sut.Handle = .{};
    const no_bus: test_sut.Cfg = .{ .bus = .{}, .target_7b = 0x36 };
    try std.testing.expectEqual(test_sut.Status.invalid_arg, test_sut.open(&h, &no_bus));
    const c = chip.cfg();
    try std.testing.expectEqual(test_sut.Status.hw_not_ready, test_sut.open(&h, &c));
    chip.regs[test_sut.reg_version] = 0xFFFF;
    try std.testing.expectEqual(test_sut.Status.hw_not_ready, test_sut.open(&h, &c));
    chip.fail_reg = test_sut.reg_version;
    try std.testing.expectEqual(@as(u16, 0x205), @backingInt(test_sut.open(&h, &c)));
    try std.testing.expect(!h.opened);
}

test "read decodes the three registers and close clears the handle" {
    var chip: Chip = .{};
    chip.regs[test_sut.reg_version] = 0x0012;
    chip.regs[test_sut.reg_vcell] = 0xA000;
    chip.regs[test_sut.reg_soc] = 0x3200;
    chip.regs[test_sut.reg_crate] = 0x0010;
    const c = chip.cfg();
    var h: test_sut.Handle = .{};
    try std.testing.expectEqual(test_sut.Status.ok, test_sut.open(&h, &c));
    var s: test_sut.State = undefined;
    try std.testing.expectEqual(test_sut.Status.ok, test_sut.read(&h, &s));
    try std.testing.expectEqual(@as(u16, 3200), s.vcell_mv);
    try std.testing.expectEqual(@as(u8, 50), s.soc_pct);
    try std.testing.expect(s.charging);
    try std.testing.expectEqual(test_sut.Status.ok, test_sut.close(&h));
    try std.testing.expect(!h.opened);
    try std.testing.expectEqual(test_sut.Status.not_initialized, test_sut.read(&h, &s));
    try std.testing.expectEqual(test_sut.Status.not_initialized, test_sut.close(&h));
}

test "read stops at the first failing register" {
    var chip: Chip = .{};
    chip.regs[test_sut.reg_version] = 0x0012;
    const c = chip.cfg();
    var h: test_sut.Handle = .{};
    try std.testing.expectEqual(test_sut.Status.ok, test_sut.open(&h, &c));
    chip.fail_reg = test_sut.reg_soc;
    chip.reads = 0;
    var s: test_sut.State = undefined;
    try std.testing.expectEqual(@as(u16, 0x205), @backingInt(test_sut.read(&h, &s)));
    try std.testing.expectEqual(@as(u32, 2), chip.reads);
}
