//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for ADC16H converter, scan groups, window comparator, and
//! oversampling (RA8FW-1530), replacing adc.c.

const common = @import("abi_common.zig");
const adc = @import("internal/adc.zig");

const tag = "ADC";

extern fn ra8_mstp_enable(id: u16) u16;
extern fn ra8_mstp_disable(id: u16) u16;

var state: adc.State = .{};

const Hw = struct {
    fn ptr(off: usize) *volatile u32 {
        return @ptrFromInt(adc.base + off);
    }
    pub fn read32(_: Hw, off: usize) u32 {
        return ptr(off).*;
    }
    pub fn write32(_: Hw, off: usize, val: u32) void {
        ptr(off).* = val;
    }
};

const Ops = struct {
    pub fn mstpEnable(_: Ops, id: u16) u16 {
        return ra8_mstp_enable(id);
    }
    pub fn mstpDisable(_: Ops, id: u16) u16 {
        return ra8_mstp_disable(id);
    }
    pub fn startupWait(_: Ops) void {
        var i: u32 = 0;
        const p: *volatile u32 = &i;
        while (p.* < adc.startup_spins) {
            p.* += 1;
        }
    }
    pub fn info(_: Ops, msg: [*:0]const u8) void {
        common.ra8_log_emit_info(tag, msg);
    }
    pub fn err(_: Ops, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn errCode(_: Ops, msg: [*:0]const u8, code: u16) void {
        common.ra8_log_emit_error(tag, msg);
        common.ra8_log_emit_error_val(tag, "Error", code);
    }
};

export fn ra8_adc_init() u16 {
    return adc.init(Hw{}, Ops{}, &state);
}

export fn ra8_adc_init_configured(cfg: ?*const adc.AdcCfg) u16 {
    return adc.initConfigured(Hw{}, Ops{}, &state, cfg);
}

export fn ra8_adc_deinit() u16 {
    return adc.deinit(Hw{}, Ops{}, &state);
}

export fn ra8_adc_read_channel(channel: u8, out_raw: ?*u16) u16 {
    return adc.readChannel(Hw{}, Ops{}, channel, out_raw);
}

export fn ra8_adc_set_resolution(resolution: u8) u16 {
    return adc.setResolution(Hw{}, &state, resolution);
}

export fn ra8_adc_get_status(out_mask: ?*u16) u16 {
    return adc.getStatus(Hw{}, Ops{}, out_mask);
}

export fn ra8_adc_clear_status() u16 {
    return adc.clearStatus(Hw{});
}

export fn ra8_adc_attach_handler(fn_cb: ?adc.CompleteFn, ctx: ?*anyopaque) u16 {
    return adc.attachHandler(&state, fn_cb, ctx);
}

export fn ra8_adc_enter_stop() u16 {
    return adc.enterStop(Hw{}, Ops{});
}

export fn ra8_adc_dispatch_cnv_end(channel: u8) void {
    adc.dispatchCnvEnd(Hw{}, &state, channel);
}

export fn ra8_adc_configure_scan_group(group: u8, cfg: ?*const adc.ScanGroupCfg) u16 {
    return adc.configureScanGroup(Hw{}, Ops{}, &state, group, cfg);
}

export fn ra8_adc_start_group(group: u8) u16 {
    return adc.startGroup(Hw{}, group);
}

export fn ra8_adc_stop_group(group: u8) u16 {
    return adc.stopGroup(Hw{}, group);
}

export fn ra8_adc_read_group_results(group: u8, out_buf: ?[*]u16, out_count: ?*u8) u16 {
    return adc.readGroupResults(Hw{}, Ops{}, &state, group, out_buf, out_count);
}

export fn ra8_adc_set_continuous_scan(group: u8, enable: bool) u16 {
    return adc.setContinuousScan(Hw{}, group, enable);
}

export fn ra8_adc_set_compare_window(channel: u8, low: u16, high: u16) u16 {
    return adc.setCompareWindow(Hw{}, channel, low, high);
}

export fn ra8_adc_set_oversampling(channel: u8, mode: u8) u16 {
    return adc.setOversampling(Hw{}, Ops{}, channel, mode);
}
