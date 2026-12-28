//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for core SSIE lifecycle, FIFO streaming, status, and IRQ dispatch
//!. Owns g_ssie_runtime shared with ssie_stream.

const common = @import("hal_common.zig");
const ssie = @import("internal/ssie.zig");

const tag = "SSIE";

pub const ra8_ssie_runtime_slot = common.SharedVar([ssie.channel_count]ssie.Runtime, "__ra8_hal_ssie_ra8_ssie_runtime", .{ .{}, .{} });

pub const ssie_slot_slot = common.SharedVar(ssie.EventSlot, "__ra8_hal_ssie_ssie_slot", .{});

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
    return ssie.init(Hw{}, &ra8_ssie_runtime_slot.ptr().*, channel, cfg);
}

pub fn ra8_ssie_deinit(channel: u8) u16 {
    return ssie.deinit(Hw{}, &ra8_ssie_runtime_slot.ptr().*, channel);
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
    ssie_slot_slot.ptr().* = .{ .func = func, .ctx = ctx };
    return ssie.ok;
}

pub fn ra8_ssie_dispatch(channel: u8) void {
    ssie.dispatch(Hw{}, &ssie_slot_slot.ptr().*, channel);
}

pub fn ra8_ssie_enter_stop(channel: u8) u16 {
    if (channel >= ssie.channel_count) return ssie.invalid_arg;
    return common.ra8_mstp_disable(ssie.mstp_table[channel]);
}

pub fn ra8_ssie_exit_stop(channel: u8) u16 {
    if (channel >= ssie.channel_count) return ssie.invalid_arg;
    return common.ra8_mstp_enable(ssie.mstp_table[channel]);
}
