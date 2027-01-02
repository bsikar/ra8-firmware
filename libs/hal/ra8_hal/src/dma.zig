//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the ra8_dma_* channel allocator (RA8FW-741). The channel
//! table lives here; the logic is in internal/dma.zig. The DMAC channel
//! driver is dmac.zig (RA8FW-746); module-stop control lives in mstp.zig.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const dma = @import("internal/dma.zig");

const tag = "DMA";

const ra8_dmac_start = @import("direct/dmac.zig").ra8_dmac_start;
const ra8_dmac_start_triggered = @import("direct/dmac.zig").ra8_dmac_start_triggered;
const ra8_dmac_stop = @import("direct/dmac.zig").ra8_dmac_stop;

var state: dma.State = .{};

const C = struct {
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub fn dmacStart(_: C, channel: u8, cfg: *const dma.Config) u16 {
        return ra8_dmac_start(channel, cfg);
    }
    pub fn dmacStartTriggered(_: C, channel: u8, cfg: *const dma.Config, trigger: u16) u16 {
        return ra8_dmac_start_triggered(channel, cfg, trigger);
    }
    pub fn dmacStop(_: C, channel: u8) u16 {
        return ra8_dmac_stop(channel);
    }
    pub const nullPtr = common.Log(tag).nullPtr;
    pub const logError = common.Log(tag).logError;
    pub const logInfo = common.Log(tag).logInfo;
    pub fn fail(_: C, msg: [:0]const u8, err: u16) void {
        common.logErrorVal(tag, msg, err);
    }
    pub inline fn dsb(_: C) void {
        common.dsb();
    }
};

pub fn ra8_dma_init() u16 {
    return state.init(C{});
}

pub fn ra8_dma_deinit() u16 {
    return state.deinit(C{});
}

pub fn ra8_dma_request(req: ?*const dma.Request, out_channel: ?*u8) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return state.request(C{}, req, out_channel);
}

pub fn ra8_dma_release(channel: u8) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return state.release(C{}, channel);
}

pub fn ra8_dma_channel_is_busy(channel: u8, out_busy: ?*bool) u16 {
    return state.isBusy(C{}, channel, out_busy);
}

pub fn ra8_dma_dispatch_complete(channel: u8) void {
    state.dispatch(channel);
}

/// Host-only, like the C RA8_OFF_TARGET guard: the copy of the request
/// that claimed `channel`, or null when it is out of range or free.
pub fn fakePeek(channel: u8) ?*const dma.Request {
    return state.peek(channel);
}
