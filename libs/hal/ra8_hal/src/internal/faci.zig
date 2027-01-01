//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure FACI Code/Data Flash driver for RA8E1 and RA4T1 (`RA8FW-2475`).

const std = @import("std");
const r = @import("ra8_regs").faci;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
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
