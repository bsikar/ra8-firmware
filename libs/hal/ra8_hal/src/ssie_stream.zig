//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the SSIE DMA and isochronous FIFO functions in ra8_ssie
//! (RA8FW-605). ra8_ssie still owns g_ssie_runtime and the channel
//! register lookup; they are reached here as C symbols.

const common = @import("hal_common.zig");
const s = @import("internal/ssie_stream.zig");

const tag = "SSIE";

inline fn ra8_ssie_runtime_ptr() *[s.channel_count]s.Runtime {
    return @ptrCast(@alignCast(&@import("ssie.zig").ra8_ssie_runtime));
}
const ssie_mod = @import("internal/ssie.zig");
fn ssie_internal_regs(channel: u8) ?*volatile anyopaque {
    if (channel >= ssie_mod.channel_count) return null;
    return @ptrFromInt(ssie_mod.regAddr(channel, 0));
}
inline fn ra8_dmac_start(_p0: u8, _p1: *const s.DmacConfig) u16 {
    const target = @import("direct/dmac.zig").ra8_dmac_start;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_dmac_stop(_p0: u8) u16 {
    const target = @import("direct/dmac.zig").ra8_dmac_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}

const Hw = struct {
    pub fn regs(_: Hw, ch: u8) ?usize {
        const p = ssie_internal_regs(ch) orelse return null;
        return @intFromPtr(p);
    }
    pub const read32 = common.AbsMmio.read32;
    pub const write32 = common.AbsMmio.write32;
    pub fn runtime(_: Hw, ch: u8) *s.Runtime {
        return &ra8_ssie_runtime_ptr().*[ch];
    }
    pub fn dmacStart(_: Hw, ch: u8, cfg: *const s.DmacConfig) u16 {
        return ra8_dmac_start(ch, cfg);
    }
    pub fn dmacStop(_: Hw, ch: u8) u16 {
        return ra8_dmac_stop(ch);
    }
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
};

pub fn ra8_ssie_attach_dma(channel: u8, dma: ?*const s.DmaCfg) u16 {
    return s.attachDma(Hw{}, channel, dma);
}

pub fn ra8_ssie_detach_dma(channel: u8) u16 {
    return s.detachDma(Hw{}, channel);
}

pub fn ra8_ssie_attach_dma_pair(channel: u8, tx_dma_channel: u8, rx_dma_channel: u8) u16 {
    return s.attachDmaPair(Hw{}, channel, tx_dma_channel, rx_dma_channel);
}

pub fn ra8_ssie_send_iso(channel: u8, buffer: ?[*]const u32, samples: u16) u16 {
    return s.sendIso(Hw{}, channel, buffer, samples);
}

pub fn ra8_ssie_recv_iso(channel: u8, buffer: ?[*]u32, max_samples: u16, out_got: ?*u16) u16 {
    return s.recvIso(Hw{}, channel, buffer, max_samples, out_got);
}
