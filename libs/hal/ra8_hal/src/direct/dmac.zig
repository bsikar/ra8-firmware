//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for DMAC0 (channels 0..7) and DMAC1 (channels 8..15).
//! - `ra8_dmac_*` targets DMAC0 (channels 0..7) for full backwards compatibility.
//! - `ra8_dmac1_*` targets DMAC1 (channels 8..15, `0x4000_A400`, `R_DMA1` `0x4000_A880`, `DELSR8..15`).
//! - `ra8_dmac_any_*` targets unified channels 0..15 across both controllers.

const std = @import("std");
const regs_dmac = @import("ra8_regs").dmac;
const common = @import("../hal_common.zig");
const dmac = @import("../internal/dmac.zig");
const dma = @import("../internal/dma.zig");

const tag = "DMAC";

comptime {
    if (dmac.dmac0_base != regs_dmac.ra8_dmac0_base_addr) @compileError("DMAC0 base mismatch");
    if (dmac.dmac1_base != regs_dmac.ra8_dmac1_base_addr) @compileError("DMAC1 base mismatch");
    if (dmac.dma0_shared_base != regs_dmac.ra8_dma_base_addr) @compileError("R_DMA base mismatch");
    if (dmac.dma1_shared_base != regs_dmac.ra8_dma1_base_addr) @compileError("R_DMA1 base mismatch");
    if (dmac.delsr0_base != regs_dmac.ra8_dma_delsr_base_addr) @compileError("DELSR0 base mismatch");
    if (dmac.delsr1_base != regs_dmac.ra8_dma1_delsr_base_addr) @compileError("DELSR8 base mismatch");
}

pub const channel_count = dmac.channel_count;
pub const dmac0_channel_count = dmac.dmac0_channel_count;
pub const dmac1_channel_count = dmac.dmac1_channel_count;
pub const channelAddr = dmac.channelAddr;
pub const dmastAddr = dmac.dmastAddr;
pub const delsrAddr = dmac.delsrAddr;
pub const mstpIdForChannel = dmac.mstpIdForChannel;

var slots: dmac.Slots = .{};

const Hw0 = struct {
    pub fn channel(_: Hw0, ch: u8) ?*volatile dmac.ChannelRegs {
        if (ch >= dmac.dmac0_channel_count) return null;
        return @ptrFromInt(dmac.channelAddr(ch).?);
    }
    pub fn dmast(_: Hw0) *volatile u8 {
        return @ptrFromInt(dmac.dma0_shared_base);
    }
    pub fn dmastFor(_: Hw0, _: u8) *volatile u8 {
        return @ptrFromInt(dmac.dma0_shared_base);
    }
    pub fn delsr(_: Hw0, ch: u8) *volatile u32 {
        return @ptrFromInt(dmac.delsrAddr(ch) orelse dmac.delsr0_base);
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub const nullPtr = common.Log(tag).nullPtr;
    pub fn fail(_: Hw0, msg: [:0]const u8, err: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", err);
    }
    pub const infoVal = common.Log(tag).infoVal;
    pub const dsb = common.Ops(tag).dsb;
};

const Hw1 = struct {
    pub fn channel(_: Hw1, ch: u8) ?*volatile dmac.ChannelRegs {
        if (!dmac.isDmac1(ch)) return null;
        return @ptrFromInt(dmac.channelAddr(ch).?);
    }
    pub fn dmast(_: Hw1) *volatile u8 {
        return @ptrFromInt(dmac.dma1_shared_base);
    }
    pub fn dmastFor(_: Hw1, _: u8) *volatile u8 {
        return @ptrFromInt(dmac.dma1_shared_base);
    }
    pub fn delsr(_: Hw1, ch: u8) *volatile u32 {
        return @ptrFromInt(dmac.delsrAddr(ch) orelse dmac.delsr1_base);
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub const nullPtr = common.Log(tag).nullPtr;
    pub fn fail(_: Hw1, msg: [:0]const u8, err: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", err);
    }
    pub const infoVal = common.Log(tag).infoVal;
    pub const dsb = common.Ops(tag).dsb;
};

const HwAny = struct {
    pub fn channel(_: HwAny, ch: u8) ?*volatile dmac.ChannelRegs {
        const addr = dmac.channelAddr(ch) orelse return null;
        return @ptrFromInt(addr);
    }
    pub fn dmast(_: HwAny) *volatile u8 {
        return @ptrFromInt(dmac.dma0_shared_base);
    }
    pub fn dmastFor(_: HwAny, ch: u8) *volatile u8 {
        const addr = dmac.dmastAddr(ch) orelse dmac.dma0_shared_base;
        return @ptrFromInt(addr);
    }
    pub fn delsr(_: HwAny, ch: u8) *volatile u32 {
        const addr = dmac.delsrAddr(ch) orelse dmac.delsr0_base;
        return @ptrFromInt(addr);
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub const nullPtr = common.Log(tag).nullPtr;
    pub fn fail(_: HwAny, msg: [:0]const u8, err: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", err);
    }
    pub const infoVal = common.Log(tag).infoVal;
    pub const dsb = common.Ops(tag).dsb;
};

// ---- DMAC0 (channels 0..7, backwards-compatible) ----------------------

pub fn ra8_dmac_start(channel: u8, cfg: ?*const dma.Config) u16 {
    return dmac.start(Hw0{}, channel, cfg);
}

pub fn ra8_dmac_start_triggered(channel: u8, cfg: ?*const dma.Config, trigger: u16) u16 {
    return dmac.startWithTrigger(Hw0{}, channel, cfg, trigger);
}

pub fn ra8_dmac_stop(channel: u8) u16 {
    return dmac.stop(Hw0{}, channel);
}

pub fn ra8_dmac_start_repeat(channel: u8, cfg: ?*const dma.Config) u16 {
    return dmac.startWithMode(Hw0{}, channel, cfg, dmac.mode_repeat);
}

pub fn ra8_dmac_start_block(channel: u8, cfg: ?*const dma.Config) u16 {
    return dmac.startBlock(Hw0{}, channel, cfg);
}

pub fn ra8_dmac_set_address_mode(channel: u8, src_mode: u8, dest_mode: u8) u16 {
    return dmac.setAddressMode(Hw0{}, channel, src_mode, dest_mode);
}

pub fn ra8_dmac_attach_half_complete_handler(channel: u8, f: ?dmac.CallbackFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return slots.attachDmac0(channel, true, f, ctx);
}

pub fn ra8_dmac_attach_callback(channel: u8, f: ?dmac.CallbackFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return slots.attachDmac0(channel, false, f, ctx);
}

pub fn ra8_dmac_dispatch(channel: u8) void {
    slots.dispatchDmac0(channel, false);
}

pub fn ra8_dmac_dispatch_half(channel: u8) void {
    slots.dispatchDmac0(channel, true);
}

pub fn ra8_dmac_software_trigger(channel: u8) u16 {
    return dmac.softwareTrigger(Hw0{}, channel);
}

pub fn ra8_dmac_is_active(channel: u8, out_active: ?*bool) u16 {
    return dmac.isActive(Hw0{}, channel, out_active);
}

pub fn ra8_dmac_wait_idle(channel: u8, poll_limit: u32) u16 {
    return dmac.waitIdle(Hw0{}, channel, poll_limit);
}

// ---- DMAC1 (channels 8..15, R_DMA1 0x4000_A880, DELSR8..15) -----------

pub fn ra8_dmac1_start(channel: u8, cfg: ?*const dma.Config) u16 {
    return dmac.start(Hw1{}, channel, cfg);
}

pub fn ra8_dmac1_start_triggered(channel: u8, cfg: ?*const dma.Config, trigger: u16) u16 {
    return dmac.startWithTrigger(Hw1{}, channel, cfg, trigger);
}

pub fn ra8_dmac1_stop(channel: u8) u16 {
    return dmac.stop(Hw1{}, channel);
}

pub fn ra8_dmac1_start_repeat(channel: u8, cfg: ?*const dma.Config) u16 {
    return dmac.startWithMode(Hw1{}, channel, cfg, dmac.mode_repeat);
}

pub fn ra8_dmac1_start_block(channel: u8, cfg: ?*const dma.Config) u16 {
    return dmac.startBlock(Hw1{}, channel, cfg);
}

pub fn ra8_dmac1_set_address_mode(channel: u8, src_mode: u8, dest_mode: u8) u16 {
    return dmac.setAddressMode(Hw1{}, channel, src_mode, dest_mode);
}

pub fn ra8_dmac1_attach_half_complete_handler(channel: u8, f: ?dmac.CallbackFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return slots.attachDmac1(channel, true, f, ctx);
}

pub fn ra8_dmac1_attach_callback(channel: u8, f: ?dmac.CallbackFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return slots.attachDmac1(channel, false, f, ctx);
}

pub fn ra8_dmac1_dispatch(channel: u8) void {
    slots.dispatchDmac1(channel, false);
}

pub fn ra8_dmac1_dispatch_half(channel: u8) void {
    slots.dispatchDmac1(channel, true);
}

pub fn ra8_dmac1_software_trigger(channel: u8) u16 {
    return dmac.softwareTrigger(Hw1{}, channel);
}

pub fn ra8_dmac1_is_active(channel: u8, out_active: ?*bool) u16 {
    return dmac.isActive(Hw1{}, channel, out_active);
}

pub fn ra8_dmac1_wait_idle(channel: u8, poll_limit: u32) u16 {
    return dmac.waitIdle(Hw1{}, channel, poll_limit);
}

// ---- Unified DMAC0+DMAC1 (channels 0..15) -----------------------------

pub fn ra8_dmac_any_start(channel: u8, cfg: ?*const dma.Config) u16 {
    return dmac.start(HwAny{}, channel, cfg);
}

pub fn ra8_dmac_any_start_triggered(channel: u8, cfg: ?*const dma.Config, trigger: u16) u16 {
    return dmac.startWithTrigger(HwAny{}, channel, cfg, trigger);
}

pub fn ra8_dmac_any_stop(channel: u8) u16 {
    return dmac.stop(HwAny{}, channel);
}

pub fn ra8_dmac_any_start_repeat(channel: u8, cfg: ?*const dma.Config) u16 {
    return dmac.startWithMode(HwAny{}, channel, cfg, dmac.mode_repeat);
}

pub fn ra8_dmac_any_start_block(channel: u8, cfg: ?*const dma.Config) u16 {
    return dmac.startBlock(HwAny{}, channel, cfg);
}

pub fn ra8_dmac_any_set_address_mode(channel: u8, src_mode: u8, dest_mode: u8) u16 {
    return dmac.setAddressMode(HwAny{}, channel, src_mode, dest_mode);
}

pub fn ra8_dmac_any_attach_half_complete_handler(channel: u8, f: ?dmac.CallbackFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return slots.attach(channel, true, f, ctx);
}

pub fn ra8_dmac_any_attach_callback(channel: u8, f: ?dmac.CallbackFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return slots.attach(channel, false, f, ctx);
}

pub fn ra8_dmac_any_dispatch(channel: u8) void {
    slots.dispatch(channel, false);
}

pub fn ra8_dmac_any_dispatch_half(channel: u8) void {
    slots.dispatch(channel, true);
}

pub fn ra8_dmac_any_software_trigger(channel: u8) u16 {
    return dmac.softwareTrigger(HwAny{}, channel);
}

pub fn ra8_dmac_any_is_active(channel: u8, out_active: ?*bool) u16 {
    return dmac.isActive(HwAny{}, channel, out_active);
}

pub fn ra8_dmac_any_wait_idle(channel: u8, poll_limit: u32) u16 {
    return dmac.waitIdle(HwAny{}, channel, poll_limit);
}

test "direct DMAC Hw0, Hw1, and HwAny map exact DMAC0 (0..7) and DMAC1 (8..15) register pointers" {
    const hw0 = Hw0{};
    try std.testing.expectEqual(@as(usize, 0x4000_A000), @intFromPtr(hw0.channel(0).?));
    try std.testing.expectEqual(@as(usize, 0x4000_A1C0), @intFromPtr(hw0.channel(7).?));
    try std.testing.expectEqual(@as(?*volatile dmac.ChannelRegs, null), hw0.channel(8));
    try std.testing.expectEqual(@as(usize, 0x4000_A800), @intFromPtr(hw0.dmastFor(0)));
    try std.testing.expectEqual(@as(usize, 0x4000_C280), @intFromPtr(hw0.delsr(0)));
    try std.testing.expectEqual(@as(usize, 0x4000_C29C), @intFromPtr(hw0.delsr(7)));

    const hw1 = Hw1{};
    try std.testing.expectEqual(@as(?*volatile dmac.ChannelRegs, null), hw1.channel(7));
    try std.testing.expectEqual(@as(usize, 0x4000_A400), @intFromPtr(hw1.channel(8).?));
    try std.testing.expectEqual(@as(usize, 0x4000_A5C0), @intFromPtr(hw1.channel(15).?));
    try std.testing.expectEqual(@as(?*volatile dmac.ChannelRegs, null), hw1.channel(16));
    try std.testing.expectEqual(@as(usize, 0x4000_A880), @intFromPtr(hw1.dmastFor(8)));
    try std.testing.expectEqual(@as(usize, 0x4000_C2A0), @intFromPtr(hw1.delsr(8)));
    try std.testing.expectEqual(@as(usize, 0x4000_C2BC), @intFromPtr(hw1.delsr(15)));

    const hw_any = HwAny{};
    try std.testing.expectEqual(@as(usize, 0x4000_A000), @intFromPtr(hw_any.channel(0).?));
    try std.testing.expectEqual(@as(usize, 0x4000_A400), @intFromPtr(hw_any.channel(8).?));
    try std.testing.expectEqual(@as(usize, 0x4000_A800), @intFromPtr(hw_any.dmastFor(0)));
    try std.testing.expectEqual(@as(usize, 0x4000_A880), @intFromPtr(hw_any.dmastFor(8)));
    try std.testing.expectEqual(@as(?*volatile dmac.ChannelRegs, null), hw_any.channel(16));

    // Bounds enforcement across DMAC0 (0..7), DMAC1 (8..15), and unified (0..15)
    try std.testing.expectEqual(dmac.out_of_range, ra8_dmac_stop(8));
    try std.testing.expectEqual(dmac.out_of_range, ra8_dmac_software_trigger(8));
    try std.testing.expectEqual(dmac.out_of_range, ra8_dmac1_stop(7));
    try std.testing.expectEqual(dmac.out_of_range, ra8_dmac1_stop(16));
    try std.testing.expectEqual(dmac.out_of_range, ra8_dmac1_software_trigger(0));
    try std.testing.expectEqual(dmac.out_of_range, ra8_dmac_any_stop(16));
}
