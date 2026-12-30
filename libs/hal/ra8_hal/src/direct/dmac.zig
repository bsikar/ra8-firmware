//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the DMAC channel driver (RA8FW-746). The logic is in internal/dmac.zig; this file owns the
//! register pointers and the callback slots. Module-stop control lives in mstp.zig.

const common = @import("../hal_common.zig");
const dmac = @import("../internal/dmac.zig");
const dma = @import("../internal/dma.zig");

const tag = "DMAC";
/// DMAC0 channel block and DMA controller base addresses.
const dmac0_base: usize = 0x4000A000;
const channel_stride: usize = 0x40;
const dma_shared_base: usize = 0x4000A800;
/// ICU.DELSR0..7 base address (HUM Ch 14.2.14, 0x4000_C280 + 4*ch).
const delsr_base: usize = 0x4000C280;

var slots: dmac.Slots = .{};

const Hw = struct {
    pub fn channel(_: Hw, ch: u8) ?*volatile dmac.ChannelRegs {
        if (ch >= dmac.channel_count) return null;
        return @ptrFromInt(dmac0_base + @as(usize, ch) * channel_stride);
    }
    pub fn dmast(_: Hw) *volatile u8 {
        return @ptrFromInt(dma_shared_base);
    }
    pub fn delsr(_: Hw, ch: u8) *volatile u32 {
        return @ptrFromInt(delsr_base + @as(usize, ch) * 4);
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub const nullPtr = common.Log(tag).nullPtr;
    pub fn fail(_: Hw, msg: [:0]const u8, err: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", err);
    }
    pub const infoVal = common.Log(tag).infoVal;
    pub const dsb = common.Ops(tag).dsb;
};

pub fn ra8_dmac_start(channel: u8, cfg: ?*const dma.Config) u16 {
    return dmac.start(Hw{}, channel, cfg);
}

pub fn ra8_dmac_start_triggered(channel: u8, cfg: ?*const dma.Config, trigger: u16) u16 {
    return dmac.startWithTrigger(Hw{}, channel, cfg, trigger);
}

pub fn ra8_dmac_stop(channel: u8) u16 {
    return dmac.stop(Hw{}, channel);
}

pub fn ra8_dmac_start_repeat(channel: u8, cfg: ?*const dma.Config) u16 {
    return dmac.startWithMode(Hw{}, channel, cfg, dmac.mode_repeat);
}

pub fn ra8_dmac_start_block(channel: u8, cfg: ?*const dma.Config) u16 {
    return dmac.startBlock(Hw{}, channel, cfg);
}

pub fn ra8_dmac_set_address_mode(channel: u8, src_mode: u8, dest_mode: u8) u16 {
    return dmac.setAddressMode(Hw{}, channel, src_mode, dest_mode);
}

pub fn ra8_dmac_attach_half_complete_handler(channel: u8, f: ?dmac.CallbackFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return slots.attach(channel, true, f, ctx);
}

pub fn ra8_dmac_attach_callback(channel: u8, f: ?dmac.CallbackFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return slots.attach(channel, false, f, ctx);
}

pub fn ra8_dmac_dispatch(channel: u8) void {
    slots.dispatch(channel, false);
}

pub fn ra8_dmac_dispatch_half(channel: u8) void {
    slots.dispatch(channel, true);
}

pub fn ra8_dmac_software_trigger(channel: u8) u16 {
    return dmac.softwareTrigger(Hw{}, channel);
}

pub fn ra8_dmac_is_active(channel: u8, out_active: ?*bool) u16 {
    return dmac.isActive(Hw{}, channel, out_active);
}

pub fn ra8_dmac_wait_idle(channel: u8, poll_limit: u32) u16 {
    return dmac.waitIdle(Hw{}, channel, poll_limit);
}
