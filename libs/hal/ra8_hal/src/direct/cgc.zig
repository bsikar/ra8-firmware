//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for core CGC clock bring-up and oscillation-stop hooks (RA8FW-1530).
//! Shares waitOscsf{set,clear} with cgc_usb.zig.

const builtin = @import("builtin");
const common = @import("../hal_common.zig");
const hw_cache = @import("../hw_cache.zig");
const cache = @import("../internal/cache.zig");
const cgc = @import("../internal/cgc.zig");

const tag = "CGC";
const is_freestanding_arm = builtin.os.tag == .freestanding and builtin.cpu.arch.isArm();

inline fn ra8_sram_set_wait_state_for_clock(_p0: u32, _p1: u32) u16 {
    const target = @import("../sram.zig").ra8_sram_set_wait_state_for_clock;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}

var state: cgc.State = .{};

const Regs = struct {
    fn sysPtr(comptime T: type, off: usize) *volatile T {
        return @ptrFromInt(cgc.system_base + off);
    }
    fn mrmPtr(comptime T: type, off: usize) *volatile T {
        return @ptrFromInt(cgc.mrms_base + off);
    }
    pub fn readSys8(_: Regs, off: usize) u8 {
        return sysPtr(u8, off).*;
    }
    pub fn writeSys8(_: Regs, off: usize, val: u8) void {
        sysPtr(u8, off).* = val;
    }
    pub fn readSys16(_: Regs, off: usize) u16 {
        return sysPtr(u16, off).*;
    }
    pub fn writeSys16(_: Regs, off: usize, val: u16) void {
        sysPtr(u16, off).* = val;
    }
    pub fn readSys32(_: Regs, off: usize) u32 {
        return sysPtr(u32, off).*;
    }
    pub fn writeSys32(_: Regs, off: usize, val: u32) void {
        sysPtr(u32, off).* = val;
    }
    pub fn evalSys8(_: Regs, off: usize, iter: u32, cond: bool) bool {
        return common.waitEval(sysPtr(u8, off), iter, cond);
    }
    pub fn evalSys32(_: Regs, off: usize, iter: u32, cond: bool) bool {
        return common.waitEval(sysPtr(u32, off), iter, cond);
    }
    pub fn readMrm32(_: Regs, off: usize) u32 {
        return mrmPtr(u32, off).*;
    }
    pub fn writeMrm32(_: Regs, off: usize, val: u32) void {
        mrmPtr(u32, off).* = val;
    }
    pub fn evalMrm32(_: Regs, off: usize, iter: u32, cond: bool) bool {
        return common.waitEval(mrmPtr(u32, off), iter, cond);
    }
};

const Ops = struct {
    pub fn quiesceCachesForVscr(_: Ops) cache.VoltageScalingState {
        if (comptime !is_freestanding_arm) return .{};
        return cache.quiesceForVoltageScaling(hw_cache.Hw{});
    }
    pub fn restoreCachesAfterVscr(_: Ops, saved: cache.VoltageScalingState) void {
        if (comptime !is_freestanding_arm) return;
        cache.restoreAfterVoltageScaling(hw_cache.Hw{}, saved);
    }
    pub fn sramWaitState(_: Ops, iclk_hz: u32, iclk_max_hz: u32) u16 {
        return ra8_sram_set_wait_state_for_clock(iclk_hz, iclk_max_hz);
    }
    pub const info = common.Log(tag).info;
    pub const infoVal = common.Log(tag).infoVal;
    pub const errVal = common.Log(tag).errVal;
};

pub fn ra8_cgc_init() u16 {
    return cgc.init(Regs{}, Ops{}, &state);
}

pub fn ra8_cgc_npuclk_init() u16 {
    return cgc.initNpuclk(Regs{}, Ops{});
}

pub fn ra8_cgc_use_hoco() u16 {
    return cgc.useHoco(Regs{}, Ops{}, &state);
}

pub fn ra8_cgc_get_clock_hz(id: u8, out_hz: ?*u32) u16 {
    return cgc.getClockHz(&state, id, out_hz);
}

pub fn ra8_cgc_switch_pll1_target(new_cpuclk_hz: u32) u16 {
    return cgc.switchPll1Target(Regs{}, Ops{}, &state, new_cpuclk_hz);
}

pub fn ra8_cgc_enable_stop_detection(handler: ?cgc.OstdFn, ctx: ?*anyopaque) u16 {
    return cgc.enableStopDetection(Regs{}, Ops{}, &state, handler, ctx);
}

pub fn ra8_cgc_disable_stop_detection() u16 {
    return cgc.disableStopDetection(Regs{}, Ops{}, &state);
}

pub fn ra8_cgc_fake_trigger_stop_detection() void {
    cgc.fakeTriggerStopDetection(&state);
}
