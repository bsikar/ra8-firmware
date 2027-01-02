//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the ra8_pdm_* driver (RA8FW-595). The per-channel stream state
//! lives here; the register sequences are in internal/pdm.zig.

const common = @import("hal_common.zig");
const dmac = @import("direct/dmac.zig");
const periph_dma = @import("internal/periph_dma.zig");
const pdm = @import("internal/pdm.zig");

const DmaHw = struct {
    pub fn writePeriph32(_: DmaHw, addr: usize, val: u32) void {
        common.AbsMmio.write32(.{}, addr, val);
    }
    pub fn configureAndStartDmac(_: DmaHw, plan: periph_dma.TransferPlan) u16 {
        const cfg = periph_dma.toDmacConfig(plan);
        return dmac.ra8_dmac_any_start_triggered(plan.dmac_channel, &cfg, plan.elc_event);
    }
};

const tag = "PDM";

const IsrFn = *const fn (ctx: ?*anyopaque) void;

inline fn ra8_isr_register(_p0: u16, _p1: IsrFn, _p2: ?*anyopaque, _p3: u8, _p4: ?*u16) u16 {
    const target = @import("isr.zig").ra8_isr_register;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3), common.coerceArg(P[4].?, _p4)));
}
inline fn ra8_isr_unregister(_p0: u16) u16 {
    const target = @import("isr.zig").ra8_isr_unregister;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}

var streams: [pdm.ch_count]pdm.Stream = @splat(.{});

const Mmio = common.FixedMmio(pdm.base);

fn dataIsr(ctx: ?*anyopaque) void {
    const ch: u8 = @truncate(@intFromPtr(ctx));
    pdm.dataIsr(Mmio{}, &streams, ch);
}

const C = struct {
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub fn isrRegister(_: C, event: u16, ch: u8, priority: u8) u16 {
        return ra8_isr_register(event, dataIsr, @ptrFromInt(ch), priority, null);
    }
    pub fn isrUnregister(_: C, event: u16) u16 {
        return ra8_isr_unregister(event);
    }
    pub const info = common.Log(tag).info;
    pub const err = common.Log(tag).err;
    pub fn fail(_: C, msg: [:0]const u8, code: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", code);
    }
};

pub fn ra8_pdm_init() u16 {
    return pdm.init(Mmio{}, C{});
}

pub fn ra8_pdm_deinit() u16 {
    return pdm.deinit(Mmio{}, C{});
}

pub fn ra8_pdm_configure(ch: u8, cfg: ?*const pdm.Config) u16 {
    return pdm.configure(Mmio{}, C{}, ch, cfg);
}

pub fn ra8_pdm_start(ch: u8) u16 {
    return pdm.start(Mmio{}, C{}, ch);
}

pub fn ra8_pdm_read_enable(ch: u8) u16 {
    return pdm.readEnable(Mmio{}, C{}, ch);
}

pub fn ra8_pdm_read(ch: u8, out: ?[*]i32, max: u32, out_count: ?*u32) u16 {
    return pdm.read(Mmio{}, C{}, ch, out, max, out_count);
}

pub fn ra8_pdm_stream_enable(ch: u8, cb: ?pdm.DataFn, ctx: ?*anyopaque, priority: u8) u16 {
    return pdm.streamEnable(Mmio{}, C{}, &streams, ch, cb, ctx, priority);
}

pub fn ra8_pdm_stream_disable(ch: u8) u16 {
    return pdm.streamDisable(Mmio{}, C{}, &streams, ch);
}

pub fn ra8_pdm_stop(ch: u8) u16 {
    return pdm.stop(Mmio{}, C{}, &streams, ch);
}

pub fn planRxDma(ch: u8, dmac_channel: u8, dst_addr: usize, sample_count: u16) ?periph_dma.TransferPlan {
    const ep: periph_dma.Peripheral = switch (ch) {
        0 => .pdm0_rx,
        1 => .pdm1_rx,
        2 => .pdm2_rx,
        else => return null,
    };
    return periph_dma.buildPlan(ep, dmac_channel, dst_addr, sample_count) catch null;
}

/// Opt-in DMAC0/DMAC1-backed PDM-IF capture via `periph_dma`.
/// Arms DMAC channel (`0..7` DMAC0, `8..15` DMAC1) for 32-bit reads from
/// channel `ch`'s PDDRR FIFO, enables PDM read, and starts capture.
pub fn ra8_pdm_start_dma(ch: u8, dmac_channel: u8, dst: ?[*]i32, sample_count: u16) u16 {
    const out = dst orelse {
        common.logError(tag, "dst must not be nullptr");
        return common.err_null_ptr;
    };
    const plan = planRxDma(ch, dmac_channel, @intFromPtr(out), sample_count) orelse {
        return common.err_invalid_arg;
    };
    const dma_err = periph_dma.startTransfer(DmaHw{}, plan);
    if (dma_err != common.ok) return dma_err;
    const rd_err = pdm.readEnable(Mmio{}, C{}, ch);
    if (rd_err != common.ok) {
        _ = dmac.ra8_dmac_any_stop(dmac_channel);
        return rd_err;
    }
    const start_err = pdm.start(Mmio{}, C{}, ch);
    if (start_err != common.ok) {
        _ = dmac.ra8_dmac_any_stop(dmac_channel);
    }
    return start_err;
}

pub fn ra8_pdm_stop_dma(ch: u8, dmac_channel: u8) u16 {
    const pdm_err = pdm.stop(Mmio{}, C{}, &streams, ch);
    const dma_err = dmac.ra8_dmac_any_stop(dmac_channel);
    return if (pdm_err != common.ok) pdm_err else dma_err;
}

test "pdm DMA planner maps channels 0..2 onto PDDRR FIFOs and PDM_DAT0..2 events" {
    const std = @import("std");
    const p0 = planRxDma(0, 8, 0x2210_0000, 64).?;
    try std.testing.expectEqual(@as(usize, 0x4025_61E8), p0.src_addr);
    try std.testing.expectEqual(@as(u16, 0x0BF), p0.elc_event);

    const p2 = planRxDma(2, 10, 0x2210_0400, 32).?;
    try std.testing.expectEqual(@as(usize, 0x4025_63E8), p2.src_addr);
    try std.testing.expectEqual(@as(u16, 0x0C1), p2.elc_event);

    try std.testing.expectEqual(@as(?periph_dma.TransferPlan, null), planRxDma(3, 8, 0x2210_0000, 32));
}
