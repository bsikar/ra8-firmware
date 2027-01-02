//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for core SSIE lifecycle, FIFO streaming, status, and IRQ dispatch
//!. Owns g_ssie_runtime shared with ssie_stream.

const common = @import("hal_common.zig");
const dmac = @import("direct/dmac.zig");
const periph_dma = @import("internal/periph_dma.zig");
const ssie = @import("internal/ssie.zig");

const DmaHw = struct {
    pub fn writePeriph32(_: DmaHw, addr: usize, val: u32) void {
        common.AbsMmio.write32(.{}, addr, val);
    }
    pub fn configureAndStartDmac(_: DmaHw, plan: periph_dma.TransferPlan) u16 {
        const cfg = periph_dma.toDmacConfig(plan);
        return dmac.ra8_dmac_any_start_triggered(plan.dmac_channel, &cfg, plan.elc_event);
    }
};

const tag = "SSIE";

pub var ra8_ssie_runtime: [ssie.channel_count]ssie.Runtime = .{ .{}, .{} };

var ssie_slot: ssie.EventSlot = .{};

inline fn ra8_ssie_detach_dma(_p0: u8) u16 {
    const target = @import("ssie_stream.zig").ra8_ssie_detach_dma;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}

const Hw = struct {
    pub const read32 = common.AbsMmio.read32;
    pub const write32 = common.AbsMmio.write32;
    pub fn waitEval(_: Hw, addr: usize, iter: u32, cond: bool) bool {
        return common.waitEval(@as(*const volatile anyopaque, @ptrFromInt(addr)), iter, cond);
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub fn detachDma(_: Hw, channel: u8) u16 {
        return ra8_ssie_detach_dma(channel);
    }
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
    pub const infoVal = common.Log(tag).infoVal;
};

pub fn ra8_ssie_init(channel: u8, cfg: ?*const ssie.Cfg) u16 {
    return ssie.init(Hw{}, &ra8_ssie_runtime, channel, cfg);
}

pub fn ra8_ssie_deinit(channel: u8) u16 {
    return ssie.deinit(Hw{}, &ra8_ssie_runtime, channel);
}

pub fn ra8_ssie_start(channel: u8, dir: u8) u16 {
    return ssie.start(Hw{}, channel, dir);
}

pub fn ra8_ssie_stop(channel: u8) u16 {
    return ssie.stop(Hw{}, channel);
}

pub fn ra8_ssie_start_recovery(channel: u8) u16 {
    return ssie.startRecovery(Hw{}, channel);
}

pub fn ra8_ssie_mute(channel: u8, enable: bool) u16 {
    return ssie.mute(Hw{}, channel, enable);
}

pub fn ra8_ssie_set_thresholds(channel: u8, tx_threshold: u8, rx_threshold: u8) u16 {
    return ssie.setThresholds(Hw{}, channel, tx_threshold, rx_threshold);
}

pub fn ra8_ssie_write_sample(channel: u8, sample: u32) u16 {
    return ssie.writeSample(Hw{}, channel, sample);
}

pub fn ra8_ssie_read_sample(channel: u8, out: ?*u32) u16 {
    return ssie.readSample(Hw{}, channel, out);
}

pub fn ra8_ssie_write_buffer(channel: u8, buffer: ?[*]const u32, samples: u16, out_written: ?*u16) u16 {
    return ssie.writeBuffer(Hw{}, channel, buffer, samples, out_written);
}

pub fn ra8_ssie_read_buffer(channel: u8, buffer: ?[*]u32, samples: u16, out_read: ?*u16) u16 {
    return ssie.readBuffer(Hw{}, channel, buffer, samples, out_read);
}

pub fn ra8_ssie_get_status(channel: u8, out: ?*ssie.Status) u16 {
    return ssie.getStatus(Hw{}, channel, out);
}

pub fn ra8_ssie_clear_status(channel: u8, mask: u32) u16 {
    return ssie.clearStatus(Hw{}, channel, mask);
}

pub fn ra8_ssie_set_irq_enable(channel: u8, mask: u32, enable: bool) u16 {
    return ssie.setIrqEnable(Hw{}, channel, mask, enable);
}

pub fn ra8_ssie_attach_handler(func: ?ssie.EventFn, ctx: ?*anyopaque) u16 {
    ssie_slot = .{ .func = func, .ctx = ctx };
    return ssie.ok;
}

pub fn ra8_ssie_dispatch(channel: u8) void {
    ssie.dispatch(Hw{}, &ssie_slot, channel);
}

pub fn ra8_ssie_enter_stop(channel: u8) u16 {
    if (channel >= ssie.channel_count) return ssie.invalid_arg;
    return common.ra8_mstp_disable(ssie.mstp_table[channel]);
}

pub fn ra8_ssie_exit_stop(channel: u8) u16 {
    if (channel >= ssie.channel_count) return ssie.invalid_arg;
    return common.ra8_mstp_enable(ssie.mstp_table[channel]);
}

pub fn planDma(channel: u8, is_tx: bool, dmac_channel: u8, buf_addr: usize, samples: u16) ?periph_dma.TransferPlan {
    const ep: periph_dma.Peripheral = switch (channel) {
        0 => if (is_tx) .ssie0_tx else .ssie0_rx,
        1 => if (is_tx) .ssie1_tx else .ssie1_rx,
        else => return null,
    };
    return periph_dma.buildPlan(ep, dmac_channel, buf_addr, samples) catch null;
}

/// Opt-in DMAC0/DMAC1-backed SSIE TX FIFO transfer via `periph_dma` (`SSIFTDR`).
pub fn ra8_ssie_start_tx_dma(channel: u8, dmac_channel: u8, src: ?[*]const u32, samples: u16) u16 {
    const buf = src orelse {
        common.logError(tag, "src must not be nullptr");
        return common.err_null_ptr;
    };
    const plan = planDma(channel, true, dmac_channel, @intFromPtr(buf), samples) orelse return ssie.invalid_arg;
    const rc = periph_dma.startTransfer(DmaHw{}, plan);
    if (rc == ssie.ok) {
        ra8_ssie_runtime[channel].tx_dma_channel = dmac_channel;
        ra8_ssie_runtime[channel].dma_attached = true;
    }
    return rc;
}

/// Opt-in DMAC0/DMAC1-backed SSIE RX FIFO transfer via `periph_dma` (`SSIFRDR`).
pub fn ra8_ssie_start_rx_dma(channel: u8, dmac_channel: u8, dst: ?[*]u32, samples: u16) u16 {
    const buf = dst orelse {
        common.logError(tag, "dst must not be nullptr");
        return common.err_null_ptr;
    };
    const plan = planDma(channel, false, dmac_channel, @intFromPtr(buf), samples) orelse return ssie.invalid_arg;
    const rc = periph_dma.startTransfer(DmaHw{}, plan);
    if (rc == ssie.ok) {
        ra8_ssie_runtime[channel].rx_dma_channel = dmac_channel;
        ra8_ssie_runtime[channel].dma_attached = true;
    }
    return rc;
}

pub fn ra8_ssie_stop_dma(dmac_channel: u8) u16 {
    return dmac.ra8_dmac_any_stop(dmac_channel);
}

test "ssie DMA planner maps SSIE0/1 TX/RX FIFOs and ELC events onto DMAC0/1" {
    const std = @import("std");
    const tx0 = planDma(0, true, 3, 0x2200_4000, 128).?;
    try std.testing.expectEqual(@as(usize, 0x4025_D018), tx0.dst_addr);
    try std.testing.expectEqual(@as(u16, 0x0B3), tx0.elc_event);
    try std.testing.expect(tx0.src_increment and !tx0.dst_increment);

    const rx0 = planDma(0, false, 4, 0x2200_4400, 128).?;
    try std.testing.expectEqual(@as(usize, 0x4025_D01C), rx0.src_addr);
    try std.testing.expectEqual(@as(u16, 0x0B4), rx0.elc_event);

    const tx1 = planDma(1, true, 9, 0x2200_4800, 64).?;
    try std.testing.expectEqual(@as(usize, 0x4025_D118), tx1.dst_addr);
    try std.testing.expectEqual(@as(u16, 0x0B9), tx1.elc_event);

    const rx1 = planDma(1, false, 14, 0x2200_4C00, 64).?;
    try std.testing.expectEqual(@as(usize, 0x4025_D11C), rx1.src_addr);
    try std.testing.expectEqual(@as(u16, 0x0B9), rx1.elc_event);

    try std.testing.expectEqual(@as(?periph_dma.TransferPlan, null), planDma(2, true, 0, 0x2200_4000, 64));
}
