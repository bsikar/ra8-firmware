//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for SCI_B init, polling I/O, async read/write, abort, and baud
//! control. Owns s_sci_state shared with sci_ctl / sci_dma_isr.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const sci = @import("internal/sci.zig");
const sd = @import("internal/sci_dma_isr.zig");

const tag = "SCI";
const freestanding = builtin.os.tag == .freestanding;

export var s_sci_state: [sci.channel_count]sd.State = @splat(.{});

const sci_cfg_mod = @import("internal/sci_cfg.zig");
const sci_ctl_mod = @import("internal/sci_ctl.zig");
const priv_ra8_sci_brr = sci_cfg_mod.brr;
fn priv_ra8_sci_ccr1(c: *const anyopaque) u32 {
    return sci_cfg_mod.ccr1(@as(*const sci_cfg_mod.Cfg, @ptrCast(@alignCast(c))).*);
}
fn priv_ra8_sci_ccr2(c: *const anyopaque) u32 {
    return sci_cfg_mod.ccr2(@as(*const sci_cfg_mod.Cfg, @ptrCast(@alignCast(c))).*);
}
fn priv_ra8_sci_ccr3(c: *const anyopaque) u32 {
    return sci_cfg_mod.ccr3(@as(*const sci_cfg_mod.Cfg, @ptrCast(@alignCast(c))).*);
}
const priv_ra8_sci_mstp_id = sci_ctl_mod.mstpId;
extern fn ra8_mstp_enable(id: u16) u16;
extern fn ra8_mstp_disable(id: u16) u16;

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
    pub fn guardEnter(_: Hw) u32 {
        if (!freestanding) return 0;
        const saved = asm volatile ("mrs %[r], primask"
            : [r] "=r" (-> u32),
        );
        asm volatile ("cpsid i" ::: .{ .memory = true });
        return saved;
    }
    pub fn guardExit(_: Hw, saved: u32) void {
        if (!freestanding) return;
        asm volatile ("msr primask, %[s]"
            :
            : [s] "r" (saved),
            : .{ .memory = true });
    }
    pub fn mstpEnable(_: Hw, channel: u8) u16 {
        return ra8_mstp_enable(priv_ra8_sci_mstp_id(channel));
    }
    pub fn mstpDisable(_: Hw, channel: u8) u16 {
        return ra8_mstp_disable(priv_ra8_sci_mstp_id(channel));
    }
    pub fn brr(_: Hw, pclk_hz: u32, baud: u32) u8 {
        return priv_ra8_sci_brr(pclk_hz, baud);
    }
    pub fn ccr1(_: Hw, cfg: *const anyopaque) u32 {
        return priv_ra8_sci_ccr1(cfg);
    }
    pub fn ccr2(_: Hw, cfg: *const anyopaque) u32 {
        return priv_ra8_sci_ccr2(cfg);
    }
    pub fn ccr3(_: Hw, cfg: *const anyopaque) u32 {
        return priv_ra8_sci_ccr3(cfg);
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

export fn ra8_sci_init(channel: u8, cfg: ?*const anyopaque) u16 {
    return sci.init(Hw{}, &s_sci_state, channel, cfg);
}

export fn ra8_sci_deinit(channel: u8) u16 {
    return sci.deinit(Hw{}, &s_sci_state, channel);
}

export fn ra8_sci_putc_polling(channel: u8, byte: u8) u16 {
    return sci.putcPolling(Hw{}, channel, byte);
}

export fn ra8_sci_getc_polling(channel: u8, out_byte: ?*u8) u16 {
    return sci.getcPolling(Hw{}, channel, out_byte);
}

export fn ra8_sci_write_polling(channel: u8, data: ?[*]const u8, len: u32) u16 {
    return sci.writePolling(Hw{}, channel, data, len);
}

export fn ra8_sci_flush(channel: u8) u16 {
    return sci.flush(Hw{}, channel);
}

export fn ra8_sci_set_baud(channel: u8, baud: u32, pclk_hz: u32) u16 {
    return sci.setBaud(Hw{}, channel, baud, pclk_hz);
}

export fn ra8_sci_write(channel: u8, data: ?[*]const u8, len: u32) u16 {
    return sci.writeAsync(Hw{}, &s_sci_state, channel, data, len);
}

export fn ra8_sci_read(channel: u8, buf: ?[*]u8, len: u32) u16 {
    return sci.readAsync(Hw{}, &s_sci_state, channel, buf, len);
}

export fn ra8_sci_abort(channel: u8, direction: u8) u16 {
    return sci.abort(Hw{}, &s_sci_state, channel, direction);
}

export fn ra8_sci_read_stop(channel: u8, remaining: ?*u32) u16 {
    return sci.readStop(Hw{}, &s_sci_state, channel, remaining);
}

export fn ra8_sci_receive_suspend(channel: u8) u16 {
    return sci.receiveSuspend(Hw{}, channel);
}

export fn ra8_sci_receive_resume(channel: u8) u16 {
    return sci.receiveResume(Hw{}, channel);
}
