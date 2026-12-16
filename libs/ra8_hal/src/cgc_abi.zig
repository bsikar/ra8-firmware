//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for core CGC clock bring-up and oscillation-stop hooks (RA8FW-1530),
//! replacing ra8_cgc.c. Shares priv_ra8_cgc_wait_oscsf_{set,clear} with
//! ra8_cgc_usb.c via ra8_cgc_internal.h.

const common = @import("abi_common.zig");
const cgc = @import("internal/cgc.zig");

const tag = "CGC";

extern fn ra8_sram_set_wait_state_for_clock(iclk_hz: u32, iclk_max_hz: u32) u16;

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
    pub fn sramWaitState(_: Ops, iclk_hz: u32, iclk_max_hz: u32) u16 {
        return ra8_sram_set_wait_state_for_clock(iclk_hz, iclk_max_hz);
    }
    pub fn info(_: Ops, msg: [*:0]const u8) void {
        common.ra8_log_emit_info(tag, msg);
    }
    pub fn infoVal(_: Ops, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_info_val(tag, msg, val);
    }
    pub fn errVal(_: Ops, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_error_val(tag, msg, val);
    }
};

export fn priv_ra8_cgc_wait_oscsf_set(bit: u8) u16 {
    return cgc.waitOscsf(Regs{}, bit, true);
}

export fn priv_ra8_cgc_wait_oscsf_clear(bit: u8) u16 {
    return cgc.waitOscsf(Regs{}, bit, false);
}

export fn ra8_cgc_init() u16 {
    return cgc.init(Regs{}, Ops{}, &state);
}

export fn ra8_cgc_npuclk_init() u16 {
    return cgc.initNpuclk(Regs{}, Ops{});
}

export fn ra8_cgc_use_hoco() u16 {
    return cgc.useHoco(Regs{}, Ops{});
}

export fn ra8_cgc_get_clock_hz(id: u8, out_hz: ?*u32) u16 {
    return cgc.getClockHz(&state, id, out_hz);
}

export fn ra8_cgc_switch_pll1_target(new_cpuclk_hz: u32) u16 {
    return cgc.switchPll1Target(Regs{}, Ops{}, &state, new_cpuclk_hz);
}

export fn ra8_cgc_enable_stop_detection(handler: ?cgc.OstdFn, ctx: ?*anyopaque) u16 {
    return cgc.enableStopDetection(Ops{}, &state, handler, ctx);
}

export fn ra8_cgc_disable_stop_detection() u16 {
    return cgc.disableStopDetection(Ops{}, &state);
}

export fn ra8_cgc_fake_trigger_stop_detection() void {
    cgc.fakeTriggerStopDetection(&state);
}
