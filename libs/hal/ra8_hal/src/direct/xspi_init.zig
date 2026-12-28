//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_xspi_init, ra8_xspi_direct_command and ra8_xspi_deinit
//! (RA8FW-868). Logic lives in internal/xspi_init.zig; the callback table is
//! s_xspi_state in xspi_events.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("../hal_common.zig");
const ev = @import("../internal/xspi_events.zig");
const ini = @import("../internal/xspi_init.zig");

const tag = "XSPI";
const sys_base: usize = 0x4001_E000;
const off_prcr: usize = 0x3FA;
const off_ckdivcr: usize = 0x06D;
const off_ckcr: usize = 0x075;

inline fn s_xspi_state_ptr() *[ev.instance_count]ev.State {
    return @ptrCast(@alignCast(@import("../xspi_events.zig").s_xspi_state_slot.ptr()));
}

/// Static C flag `s_xspi_clock_inited`: the clock block runs once per boot.
pub const clock_inited_slot = common.SharedVar(bool, "__ra8_hal_direct_xspi_init_clock_inited", false);

fn sys8(off: usize) *volatile u8 {
    return @ptrFromInt(sys_base + off);
}

const Regs = struct {
    base: usize,

    pub fn write(self: Regs, off: usize, v: u32) void {
        if (self.base == 0) return;
        @as(*volatile u32, @ptrFromInt(self.base + off)).* = v;
    }
    pub fn spin(_: Regs) void {
        var i: u32 = 0;
        while (i < ini.reset_spin) : (i += 1) std.mem.doNotOptimizeAway(i);
    }
};

const Hw = struct {
    pub fn prcr(_: Hw, value: u16) void {
        @as(*volatile u16, @ptrFromInt(sys_base + off_prcr)).* = value;
    }
    pub fn writeDivcr(_: Hw, v: u8) void {
        sys8(off_ckdivcr).* = v;
    }
    pub fn writeCkcr(_: Hw, v: u8) void {
        sys8(off_ckcr).* = v;
    }
    pub fn waitSrdy(_: Hw, set: bool) bool {
        const reg = sys8(off_ckcr);
        var i: u32 = 0;
        while (i < ini.ckcr_spin) : (i += 1) {
            const cond = ((reg.* & ini.srdy) != 0) == set;
            if (common.waitEval(reg, i, cond)) return true;
        }
        return false;
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub fn regs(_: Hw, instance: u8) Regs {
        return .{ .base = ev.instanceBase(instance) orelse 0 };
    }
    pub const info = common.Log(tag).info;
    pub const infoVal = common.Log(tag).infoVal;
    pub const err = common.Log(tag).err;
    pub fn fail(_: Hw, msg: [:0]const u8, code: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", code);
    }
};

pub fn ra8_xspi_init(instance: u8, mode: u32) u16 {
    return ini.init(Hw{}, instance, mode, &clock_inited_slot.ptr().*);
}

pub fn ra8_xspi_direct_command(instance: u8, cmd_buf: ?[*]const u8, len: u8) u16 {
    const buf = cmd_buf orelse {
        common.logError(tag, "cmd_buf must not be nullptr");
        return common.err_null_ptr;
    };
    if (len > ini.cmd_max_bytes) return common.err_invalid_size;
    const b = ev.instanceBase(instance) orelse return common.err_out_of_range;
    ini.packCommand(Regs{ .base = b }, buf[0..len]);
    return 0;
}

pub fn ra8_xspi_deinit(instance: u8) u16 {
    const b = ev.instanceBase(instance) orelse {
        common.logError(tag, "instance out of range");
        return common.err_null_ptr;
    };
    ini.deinit(Regs{ .base = b });
    s_xspi_state_ptr().*[instance] = .{};
    return common.ra8_mstp_disable(ev.mstp_ids[instance]);
}
