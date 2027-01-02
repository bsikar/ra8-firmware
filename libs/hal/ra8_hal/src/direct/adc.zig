//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ADC16H converter, scan groups, window comparator, and
//! oversampling (RA8FW-1530).

const common = @import("../hal_common.zig");
const dmac = @import("dmac.zig");
const periph_dma = @import("../internal/periph_dma.zig");
const adc = @import("../internal/adc.zig");

const DmaHw = struct {
    pub fn writePeriph32(_: DmaHw, addr: usize, val: u32) void {
        common.AbsMmio.write32(.{}, addr, val);
    }
    pub fn configureAndStartDmac(_: DmaHw, plan: periph_dma.TransferPlan) u16 {
        const cfg = periph_dma.toDmacConfig(plan);
        return dmac.ra8_dmac_any_start_triggered(plan.dmac_channel, &cfg, plan.elc_event);
    }
};

const tag = "ADC";

var state: adc.State = .{};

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
    return adc.init(Hw{}, Ops{}, &state);
}

pub fn ra8_adc_init_configured(cfg: ?*const adc.AdcCfg) u16 {
    return adc.initConfigured(Hw{}, Ops{}, &state, cfg);
}

pub fn ra8_adc_deinit() u16 {
    return adc.deinit(Hw{}, Ops{}, &state);
}

pub fn ra8_adc_read_channel(channel: u8, out_raw: ?*u16) u16 {
    return adc.readChannel(Hw{}, Ops{}, channel, out_raw);
}

pub fn ra8_adc_set_resolution(resolution: u8) u16 {
    return adc.setResolution(Hw{}, &state, resolution);
}

pub fn ra8_adc_get_status(out_mask: ?*u16) u16 {
    return adc.getStatus(Hw{}, Ops{}, out_mask);
}

pub fn ra8_adc_clear_status() u16 {
    return adc.clearStatus(Hw{});
}

pub fn ra8_adc_attach_handler(fn_cb: ?adc.CompleteFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return adc.attachHandler(&state, fn_cb, ctx);
}

pub fn ra8_adc_enter_stop() u16 {
    return adc.enterStop(Hw{}, Ops{});
}

pub fn ra8_adc_dispatch_cnv_end(channel: u8) void {
    adc.dispatchCnvEnd(Hw{}, &state, channel);
}

pub fn ra8_adc_configure_scan_group(group: u8, cfg: ?*const adc.ScanGroupCfg) u16 {
    return adc.configureScanGroup(Hw{}, Ops{}, &state, group, cfg);
}

pub fn ra8_adc_start_group(group: u8) u16 {
    return adc.startGroup(Hw{}, group);
}

pub fn ra8_adc_stop_group(group: u8) u16 {
    return adc.stopGroup(Hw{}, group);
}

pub fn ra8_adc_read_group_results(group: u8, out_buf: ?[*]u16, out_count: ?*u8) u16 {
    return adc.readGroupResults(Hw{}, Ops{}, &state, group, out_buf, out_count);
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

pub fn planScanGroupDma(group: u8, dmac_channel: u8, dst_addr: usize, sample_count: u16) ?periph_dma.TransferPlan {
    if (group >= adc.scan_groups) return null;
    return periph_dma.buildPlan(.adc16h_scan, dmac_channel, dst_addr, sample_count) catch null;
}

/// Opt-in DMAC0/DMAC1-backed ADC16H scan group acquisition via `periph_dma`.
/// Arms DMAC channel (`0..7` DMAC0, `8..15` DMAC1) for 16-bit transfers from
/// ADC16H result registers (`0x4033_8300`) and starts scan group `group`.
pub fn ra8_adc_start_group_dma(group: u8, dmac_channel: u8, dst: ?[*]u16, sample_count: u16) u16 {
    const out = dst orelse {
        common.logError(tag, "dst must not be nullptr");
        return common.err_null_ptr;
    };
    const plan = planScanGroupDma(group, dmac_channel, @intFromPtr(out), sample_count) orelse {
        return common.err_invalid_arg;
    };
    const dma_err = periph_dma.startTransfer(DmaHw{}, plan);
    if (dma_err != common.ok) return dma_err;
    const grp_err = adc.startGroup(Hw{}, group);
    if (grp_err != common.ok) {
        _ = dmac.ra8_dmac_any_stop(dmac_channel);
    }
    return grp_err;
}

pub fn ra8_adc_stop_group_dma(group: u8, dmac_channel: u8) u16 {
    const grp_err = adc.stopGroup(Hw{}, group);
    const dma_err = dmac.ra8_dmac_any_stop(dmac_channel);
    return if (grp_err != common.ok) grp_err else dma_err;
}

test "adc DMA planner maps ADC16H scan groups onto DMAC0/1 halfword transfers" {
    const std = @import("std");
    const plan = planScanGroupDma(0, 15, 0x2200_3000, 8).?;
    try std.testing.expectEqual(@as(usize, 0x4033_8300), plan.src_addr);
    try std.testing.expectEqual(@as(usize, 0x2200_3000), plan.dst_addr);
    try std.testing.expectEqual(periph_dma.TransferSize.halfword, plan.size);
    try std.testing.expectEqual(@as(u16, 8), plan.count);
    try std.testing.expectEqual(@as(u8, 15), plan.dmac_channel);

    try std.testing.expectEqual(@as(?periph_dma.TransferPlan, null), planScanGroupDma(adc.scan_groups, 0, 0x2200_3000, 8));
    try std.testing.expectEqual(@as(?periph_dma.TransferPlan, null), planScanGroupDma(0, 0, 0x2200_3001, 8));
}
