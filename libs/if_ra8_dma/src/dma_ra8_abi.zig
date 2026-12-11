//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for `fw_if_dma_ra8.h`: binds the neutral `fw_if_dma`
//! vtable to `ra8_hal` DMAC0 channel functions.

const adapter = @import("dma_adapter");

pub const Config = adapter.Config;
pub const HalConfig = adapter.HalConfig;

pub const Iface = extern struct {
    configure: *const fn (ctx: ?*anyopaque, chan: u8, cfg: Config) callconv(.c) u16,
    transfer: *const fn (ctx: ?*anyopaque, chan: u8, src: ?*const anyopaque, dst: ?*anyopaque, len: usize) callconv(.c) u16,
};

pub const Dma = opaque {};

extern fn ra8_dmac_start_block(channel: u8, cfg: *const HalConfig) callconv(.c) u16;
extern fn ra8_dmac_software_trigger(channel: u8) callconv(.c) u16;
extern fn ra8_dmac_wait_idle(channel: u8, poll_limit: u32) callconv(.c) u16;
extern fn ra8_dmac_stop(channel: u8) callconv(.c) u16;
extern fn fw_dma_bind(dma: ?*Dma, iface: ?*const Iface, ctx: ?*anyopaque) callconv(.c) u16;

const Hal = struct {
    pub fn startBlock(_: Hal, channel: u8, cfg: *const HalConfig) u16 {
        return ra8_dmac_start_block(channel, cfg);
    }
    pub fn softwareTrigger(_: Hal, channel: u8) u16 {
        return ra8_dmac_software_trigger(channel);
    }
    pub fn waitIdle(_: Hal, channel: u8, limit: u32) u16 {
        return ra8_dmac_wait_idle(channel, limit);
    }
    pub fn stop(_: Hal, channel: u8) u16 {
        return ra8_dmac_stop(channel);
    }
};

var g_state: adapter.State = .{};

fn opConfigure(_: ?*anyopaque, chan: u8, cfg: Config) callconv(.c) u16 {
    return g_state.configure(chan, cfg);
}

fn opTransfer(
    _: ?*anyopaque,
    chan: u8,
    src: ?*const anyopaque,
    dst: ?*anyopaque,
    len: usize,
) callconv(.c) u16 {
    return g_state.transfer(Hal{}, chan, src, dst, len);
}

const iface: Iface = .{
    .configure = &opConfigure,
    .transfer = &opTransfer,
};

pub export fn fw_dma_ra8_iface() callconv(.c) *const Iface {
    return &iface;
}

pub export fn fw_dma_ra8_bind(dma: ?*Dma) callconv(.c) u16 {
    return fw_dma_bind(dma, &iface, null);
}

pub export fn fw_dma_ra8_reset(chan: u8) callconv(.c) u16 {
    return g_state.reset(chan);
}
