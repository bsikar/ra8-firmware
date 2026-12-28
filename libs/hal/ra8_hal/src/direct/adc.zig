//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ADC16H converter, scan groups, window comparator, and
//! oversampling (RA8FW-1530).

const common = @import("../hal_common.zig");
const adc = @import("../internal/adc.zig");

const tag = "ADC";

pub const state_slot = common.SharedVar(adc.State, "__ra8_hal_direct_adc_state", .{});

const Hw = common.FixedMmio(adc.base);

const Ops = struct {
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub fn startupWait(_: Ops) void {
        var i: u32 = 0;
        const p: *volatile u32 = &i;
        while (p.* < adc.startup_spins) {
            p.* += 1;
        }
    }
    pub const info = common.Log(tag).info;
    pub const err = common.Log(tag).err;
    pub fn errCode(_: Ops, msg: [:0]const u8, code: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", code);
    }
};

pub fn ra8_adc_init() u16 {
    return adc.init(Hw{}, Ops{}, &state_slot.ptr().*);
}

pub fn ra8_adc_init_configured(cfg: ?*const adc.AdcCfg) u16 {
    return adc.initConfigured(Hw{}, Ops{}, &state_slot.ptr().*, cfg);
}

pub fn ra8_adc_deinit() u16 {
    return adc.deinit(Hw{}, Ops{}, &state_slot.ptr().*);
}

pub fn ra8_adc_read_channel(channel: u8, out_raw: ?*u16) u16 {
    return adc.readChannel(Hw{}, Ops{}, channel, out_raw);
}

pub fn ra8_adc_set_resolution(resolution: u8) u16 {
    return adc.setResolution(Hw{}, &state_slot.ptr().*, resolution);
}

pub fn ra8_adc_get_status(out_mask: ?*u16) u16 {
    return adc.getStatus(Hw{}, Ops{}, out_mask);
}

pub fn ra8_adc_clear_status() u16 {
    return adc.clearStatus(Hw{});
}

pub fn ra8_adc_attach_handler(fn_cb: ?adc.CompleteFn, ctx: ?*anyopaque) u16 {
    return adc.attachHandler(&state_slot.ptr().*, fn_cb, ctx);
}

pub fn ra8_adc_enter_stop() u16 {
    return adc.enterStop(Hw{}, Ops{});
}

pub fn ra8_adc_dispatch_cnv_end(channel: u8) void {
    adc.dispatchCnvEnd(Hw{}, &state_slot.ptr().*, channel);
}

pub fn ra8_adc_configure_scan_group(group: u8, cfg: ?*const adc.ScanGroupCfg) u16 {
    return adc.configureScanGroup(Hw{}, Ops{}, &state_slot.ptr().*, group, cfg);
}

pub fn ra8_adc_start_group(group: u8) u16 {
    return adc.startGroup(Hw{}, group);
}

pub fn ra8_adc_stop_group(group: u8) u16 {
    return adc.stopGroup(Hw{}, group);
}

pub fn ra8_adc_read_group_results(group: u8, out_buf: ?[*]u16, out_count: ?*u8) u16 {
    return adc.readGroupResults(Hw{}, Ops{}, &state_slot.ptr().*, group, out_buf, out_count);
}

pub fn ra8_adc_set_continuous_scan(group: u8, enable: bool) u16 {
    return adc.setContinuousScan(Hw{}, group, enable);
}

pub fn ra8_adc_set_compare_window(channel: u8, low: u16, high: u16) u16 {
    return adc.setCompareWindow(Hw{}, channel, low, high);
}

pub fn ra8_adc_set_oversampling(channel: u8, mode: u8) u16 {
    return adc.setOversampling(Hw{}, Ops{}, channel, mode);
}
