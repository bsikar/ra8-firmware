//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure FACI Code/Data Flash driver for RA8E1 and RA4T1 (`RA8FW-2475`, `RA8FW-2683`).

const std = @import("std");
const hal_options = @import("ra8_hal_options");
const regs = @import("ra8_regs");
const r = regs.faci;
const device_map = regs.device_map;
const periph_alias = @import("periph_alias.zig");
const mmio_bus = @import("mmio_bus.zig");

pub const active_device: device_map.Ra8Device = if (@hasDecl(hal_options, "mcu_variant"))
    device_map.resolveDevice(hal_options.mcu_variant)
else
    .ra8d2;
pub const periph_ns_alias: bool = hal_options.periph_ns_alias;

pub fn baseAddrFor(dev: device_map.Ra8Device, ns: bool) ?usize {
    const base = device_map.mapFor(dev).faci_base;
    if (base == 0) return null;
    return periph_alias.of(base, ns);
}

pub fn cmdAddrFor(dev: device_map.Ra8Device, ns: bool) ?usize {
    const base = device_map.mapFor(dev).faci_cmd_base;
    if (base == 0) return null;
    return periph_alias.of(base, ns);
}

pub const base_addr: usize = baseAddrFor(active_device, periph_ns_alias) orelse periph_alias.of(r.ra8_faci_base_addr, periph_ns_alias);
pub const cmd_addr: usize = cmdAddrFor(active_device, periph_ns_alias) orelse periph_alias.of(r.ra8_faci_cmd_addr, periph_ns_alias);

/// Zero-overhead FACI MMIO + command-window hardware binder.
pub fn MmioHw(comptime reg_base: usize, comptime cmd_base: usize) type {
    const Regs = mmio_bus.FixedMmio(reg_base);
    return struct {
        pub const reg_base_addr: usize = reg_base;
        pub const cmd_base_addr: usize = cmd_base;

        pub inline fn read32(_: @This(), off: usize) u32 {
            return (Regs{}).read32(off);
        }
        pub inline fn read8(_: @This(), off: usize) u8 {
            return (Regs{}).read8(off);
        }
        pub inline fn write32(_: @This(), off: usize, v: u32) void {
            (Regs{}).write32(off, v);
        }
        pub inline fn write16(_: @This(), off: usize, v: u16) void {
            (Regs{}).write16(off, v);
        }
        pub inline fn write8(_: @This(), off: usize, v: u8) void {
            (Regs{}).write8(off, v);
        }
        pub inline fn writeCmd8(_: @This(), c: u8) void {
            @as(*volatile u8, @ptrFromInt(cmd_base)).* = c;
        }
        pub inline fn writeCmd16(_: @This(), w: u16) void {
            @as(*volatile u16, @ptrFromInt(cmd_base)).* = w;
        }
    };
}

pub const DefaultHw = MmioHw(base_addr, cmd_addr);

pub fn defaultHw() DefaultHw {
    return .{};
}

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const not_supported: u16 = 0x107;
pub const hw_timeout: u16 = 0x203;
pub const hw_error: u16 = 0x204;

pub const poll_limit: u32 = 200_000;

pub const Mode = enum(u8) {
    read = 0,
    code_pe = 1,
    data_pe = 2,
};

fn waitFrdy(hw: anytype) u16 {
    var i: u32 = 0;
    while (i < poll_limit) : (i += 1) {
        if ((hw.read32(r.off_fstatr) & r.fstatr_frdy) != 0) return ok;
    }
    return hw_timeout;
}

pub fn checkErrors(hw: anytype) u16 {
    if ((hw.read8(r.off_fastat) & r.fastat_cmdlk) != 0) return hw_error;
    if ((hw.read32(r.off_fstatr) & r.fstatr_err_mask) != 0) return hw_error;
    return ok;
}

pub fn statusClear(hw: anytype) u16 {
    if ((hw.read8(r.off_fastat) & (r.fastat_cflae | r.fastat_dflae)) != 0) {
        hw.write8(r.off_fastat, 0);
    }
    hw.writeCmd8(r.cmd_status_clear);
    return waitFrdy(hw);
}

pub fn forcedStop(hw: anytype) u16 {
    hw.writeCmd8(r.cmd_forced_stop);
    return waitFrdy(hw);
}

pub fn enterPeMode(hw: anytype, mode: Mode) u16 {
    const bits: u16 = switch (mode) {
        .read => r.fentryr_read_mode,
        .code_pe => r.fentryr_cfpe,
        .data_pe => r.fentryr_dfpe,
    };
    hw.write16(r.off_fentryr, r.fentryr_key | bits);
    if (mode != .read) {
        const w = waitFrdy(hw);
        if (w != ok) return w;
    }
    return ok;
}

pub fn exitPeMode(hw: anytype) u16 {
    const w = waitFrdy(hw);
    if (w != ok) return w;
    hw.write16(r.off_fentryr, r.fentryr_key | r.fentryr_read_mode);
    return ok;
}

pub fn eraseBlock(hw: anytype, block_addr: u32) u16 {
    hw.write32(r.off_fsaddr, block_addr);
    hw.writeCmd8(r.cmd_block_erase);
    hw.writeCmd8(r.cmd_confirm);
    const w = waitFrdy(hw);
    if (w != ok) return w;
    return checkErrors(hw);
}

pub fn programHalfwords(hw: anytype, addr: u32, data: []const u16) u16 {
    if (data.len == 0 or data.len > 64) return invalid_arg;
    hw.write32(r.off_fsaddr, addr);
    hw.writeCmd8(r.cmd_program);
    hw.writeCmd8(@intCast(data.len));
    for (data) |hw16| {
        hw.writeCmd16(hw16);
    }
    hw.writeCmd8(r.cmd_confirm);
    const w = waitFrdy(hw);
    if (w != ok) return w;
    return checkErrors(hw);
}

pub fn blankCheck(hw: anytype, start_addr: u32, end_addr: u32, out_blank: *bool) u16 {
    if (end_addr < start_addr) return invalid_arg;
    hw.write32(r.off_fsaddr, start_addr);
    hw.write32(r.off_feaddr, end_addr);
    hw.writeCmd8(r.cmd_blank_check);
    hw.writeCmd8(r.cmd_confirm);
    const w = waitFrdy(hw);
    if (w != ok) return w;
    const e = checkErrors(hw);
    if (e != ok) return e;
    out_blank.* = (hw.read8(r.off_fcpsr) & 0x01) == 0;
    return ok;
}

pub fn checkErrorsHw() u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    return checkErrors(defaultHw());
}

pub fn statusClearHw() u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    return statusClear(defaultHw());
}

pub fn forcedStopHw() u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    return forcedStop(defaultHw());
}

pub fn enterPeModeHw(mode: Mode) u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    return enterPeMode(defaultHw(), mode);
}

pub fn exitPeModeHw() u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    return exitPeMode(defaultHw());
}

pub fn eraseBlockHw(block_addr: u32) u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    return eraseBlock(defaultHw(), block_addr);
}

pub fn programHalfwordsHw(addr: u32, data: []const u16) u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    return programHalfwords(defaultHw(), addr, data);
}

pub fn blankCheckHw(start_addr: u32, end_addr: u32, out_blank: *bool) u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    return blankCheck(defaultHw(), start_addr, end_addr, out_blank);
}

const MockHw = struct {
    fstatr: u32 = r.fstatr_frdy,
    fastat: u8 = 0,
    fcpsr: u8 = 0,
    fentryr: u16 = 0,
    fsaddr: u32 = 0,
    feaddr: u32 = 0,
    cmds: [16]u8 = @splat(0),
    cmd_len: usize = 0,
    data_words: [64]u16 = @splat(0),
    data_len: usize = 0,

    pub fn read32(self: *const MockHw, off: usize) u32 {
        return switch (off) {
            r.off_fstatr => self.fstatr,
            else => 0,
        };
    }
    pub fn read8(self: *const MockHw, off: usize) u8 {
        return switch (off) {
            r.off_fastat => self.fastat,
            r.off_fcpsr => self.fcpsr,
            else => 0,
        };
    }
    pub fn write32(self: *MockHw, off: usize, v: u32) void {
        if (off == r.off_fsaddr) self.fsaddr = v;
        if (off == r.off_feaddr) self.feaddr = v;
    }
    pub fn write16(self: *MockHw, off: usize, v: u16) void {
        if (off == r.off_fentryr) self.fentryr = v;
    }
    pub fn write8(self: *MockHw, off: usize, v: u8) void {
        if (off == r.off_fastat) self.fastat = v;
    }
    pub fn writeCmd8(self: *MockHw, c: u8) void {
        if (self.cmd_len < self.cmds.len) {
            self.cmds[self.cmd_len] = c;
            self.cmd_len += 1;
        }
    }
    pub fn writeCmd16(self: *MockHw, w: u16) void {
        if (self.data_len < self.data_words.len) {
            self.data_words[self.data_len] = w;
            self.data_len += 1;
        }
    }
};

test "faci enter/erase/program/blankCheck/exit sequences" {
    var hw = MockHw{};
    try std.testing.expectEqual(ok, enterPeMode(&hw, .code_pe));
    try std.testing.expectEqual(@as(u16, r.fentryr_key | r.fentryr_cfpe), hw.fentryr);

    try std.testing.expectEqual(ok, eraseBlock(&hw, 0x0200_8000));
    try std.testing.expectEqual(@as(u32, 0x0200_8000), hw.fsaddr);
    try std.testing.expectEqualSlices(u8, &.{ r.cmd_block_erase, r.cmd_confirm }, hw.cmds[0..2]);

    const payload = [_]u16{ 0x1234, 0x5678, 0x9ABC, 0xDEF0 };
    try std.testing.expectEqual(ok, programHalfwords(&hw, 0x0200_8000, &payload));
    try std.testing.expectEqualSlices(u16, &payload, hw.data_words[0..4]);

    var is_blank = false;
    try std.testing.expectEqual(ok, blankCheck(&hw, 0x0800_0000, 0x0800_00FF, &is_blank));
    try std.testing.expect(is_blank);

    hw.fastat = r.fastat_cmdlk;
    try std.testing.expectEqual(hw_error, checkErrors(&hw));
    try std.testing.expectEqual(ok, statusClear(&hw));
    try std.testing.expectEqual(ok, exitPeMode(&hw));
    try std.testing.expectEqual(@as(u16, r.fentryr_key), hw.fentryr);
}

test "faci DefaultHw resolves device_map bases per MCU variant and NS alias" {
    try std.testing.expectEqual(@as(?usize, null), baseAddrFor(.ra8d2, false));
    try std.testing.expectEqual(@as(?usize, null), baseAddrFor(.ra8p1, false));
    try std.testing.expectEqual(@as(?usize, 0x4011_E000), baseAddrFor(.ra8e1, false));
    try std.testing.expectEqual(@as(?usize, 0x5011_E000), baseAddrFor(.ra8e1, true));
    try std.testing.expectEqual(@as(?usize, 0x4010_0000), cmdAddrFor(.ra8e1, false));
    try std.testing.expectEqual(@as(?usize, 0x407F_E000), baseAddrFor(.ra4t1, false));
    try std.testing.expectEqual(@as(?usize, 0x407E_0000), cmdAddrFor(.ra4t1, false));
    _ = defaultHw();
}
