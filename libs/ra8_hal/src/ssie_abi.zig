//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for core SSIE lifecycle, FIFO streaming, status, and IRQ dispatch
//! (was ra8_ssie.c). Owns g_ssie_runtime shared with ssie_stream_abi.

const common = @import("abi_common.zig");
const ssie = @import("internal/ssie.zig");

const tag = "SSIE";

export var g_ssie_runtime: [ssie.channel_count]ssie.Runtime = .{ .{}, .{} };

var s_ssie_slot: ssie.EventSlot = .{};

extern fn ra8_mstp_enable(id: u16) u16;
extern fn ra8_mstp_disable(id: u16) u16;
extern fn ra8_ssie_detach_dma(channel: u8) u16;

const Hw = struct {
    pub fn read32(_: Hw, addr: usize) u32 {
        return @as(*const volatile u32, @ptrFromInt(addr)).*;
    }
    pub fn write32(_: Hw, addr: usize, val: u32) void {
        @as(*volatile u32, @ptrFromInt(addr)).* = val;
    }
    pub fn waitEval(_: Hw, addr: usize, iter: u32, cond: bool) bool {
        return common.waitEval(@as(*const volatile anyopaque, @ptrFromInt(addr)), iter, cond);
    }
    pub fn mstpEnable(_: Hw, id: u16) u16 {
        return ra8_mstp_enable(id);
    }
    pub fn mstpDisable(_: Hw, id: u16) u16 {
        return ra8_mstp_disable(id);
    }
    pub fn detachDma(_: Hw, channel: u8) u16 {
        return ra8_ssie_detach_dma(channel);
    }
    pub fn err(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn errVal(_: Hw, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_error_val(tag, msg, val);
    }
    pub fn infoVal(_: Hw, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_info_val(tag, msg, val);
    }
};

export fn priv_ra8_ssie_internal_regs(channel: u8) ?*volatile anyopaque {
    if (channel >= ssie.channel_count) return null;
    return @ptrFromInt(ssie.regAddr(channel, 0));
}

export fn ra8_ssie_init(channel: u8, cfg: ?*const ssie.Cfg) u16 {
    return ssie.init(Hw{}, &g_ssie_runtime, channel, cfg);
}

export fn ra8_ssie_deinit(channel: u8) u16 {
    return ssie.deinit(Hw{}, &g_ssie_runtime, channel);
}

export fn ra8_ssie_start(channel: u8, dir: u8) u16 {
    return ssie.start(Hw{}, channel, dir);
}

export fn ra8_ssie_stop(channel: u8) u16 {
    return ssie.stop(Hw{}, channel);
}

export fn ra8_ssie_start_recovery(channel: u8) u16 {
    return ssie.startRecovery(Hw{}, channel);
}

export fn ra8_ssie_mute(channel: u8, enable: bool) u16 {
    return ssie.mute(Hw{}, channel, enable);
}

export fn ra8_ssie_set_thresholds(channel: u8, tx_threshold: u8, rx_threshold: u8) u16 {
    return ssie.setThresholds(Hw{}, channel, tx_threshold, rx_threshold);
}

export fn ra8_ssie_write_sample(channel: u8, sample: u32) u16 {
    return ssie.writeSample(Hw{}, channel, sample);
}

export fn ra8_ssie_read_sample(channel: u8, out: ?*u32) u16 {
    return ssie.readSample(Hw{}, channel, out);
}

export fn ra8_ssie_write_buffer(channel: u8, buffer: ?[*]const u32, samples: u16, out_written: ?*u16) u16 {
    return ssie.writeBuffer(Hw{}, channel, buffer, samples, out_written);
}

export fn ra8_ssie_read_buffer(channel: u8, buffer: ?[*]u32, samples: u16, out_read: ?*u16) u16 {
    return ssie.readBuffer(Hw{}, channel, buffer, samples, out_read);
}

export fn ra8_ssie_get_status(channel: u8, out: ?*ssie.Status) u16 {
    return ssie.getStatus(Hw{}, channel, out);
}

export fn ra8_ssie_clear_status(channel: u8, mask: u32) u16 {
    return ssie.clearStatus(Hw{}, channel, mask);
}

export fn ra8_ssie_set_irq_enable(channel: u8, mask: u32, enable: bool) u16 {
    return ssie.setIrqEnable(Hw{}, channel, mask, enable);
}

export fn ra8_ssie_attach_handler(func: ?ssie.EventFn, ctx: ?*anyopaque) u16 {
    s_ssie_slot = .{ .func = func, .ctx = ctx };
    return ssie.ok;
}

export fn ra8_ssie_dispatch(channel: u8) void {
    ssie.dispatch(Hw{}, &s_ssie_slot, channel);
}

export fn ra8_ssie_enter_stop(channel: u8) u16 {
    if (channel >= ssie.channel_count) return ssie.invalid_arg;
    return ra8_mstp_disable(ssie.mstp_table[channel]);
}

export fn ra8_ssie_exit_stop(channel: u8) u16 {
    if (channel >= ssie.channel_count) return ssie.invalid_arg;
    return ra8_mstp_enable(ssie.mstp_table[channel]);
}
