//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for SCI_B init, polling I/O, async read/write, abort, and baud
//! control. Owns s_sci_state shared with sci_ctl / sci_dma_isr.

const builtin = @import("builtin");
const common = @import("../hal_common.zig");
const sci = @import("../internal/sci.zig");
const sd = @import("../internal/sci_dma_isr.zig");

const tag = "SCI";
const freestanding = builtin.os.tag == .freestanding;

pub var ra8_sci_state: [sci.channel_count]sd.State = @splat(.{});

inline fn ra8_sci_state_ptr() *[sci.channel_count]sd.State {
    return &ra8_sci_state;
}

const sci_cfg_mod = @import("../internal/sci_cfg.zig");
const sci_ctl_mod = @import("../internal/sci_ctl.zig");
const sci_brr = sci_cfg_mod.brr;
fn sci_ccr1(c: *const anyopaque) u32 {
    return sci_cfg_mod.ccr1(@as(*const sci_cfg_mod.Cfg, @ptrCast(@alignCast(c))).*);
}
fn sci_ccr2(c: *const anyopaque) u32 {
    return sci_cfg_mod.ccr2(@as(*const sci_cfg_mod.Cfg, @ptrCast(@alignCast(c))).*);
}
fn sci_ccr3(c: *const anyopaque) u32 {
    return sci_cfg_mod.ccr3(@as(*const sci_cfg_mod.Cfg, @ptrCast(@alignCast(c))).*);
}
const sci_mstp_id = sci_ctl_mod.mstpId;

const Hw = struct {
    pub const read32 = common.AbsMmio.read32;
    pub const write32 = common.AbsMmio.write32;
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
        return common.ra8_mstp_enable(sci_mstp_id(channel));
    }
    pub fn mstpDisable(_: Hw, channel: u8) u16 {
        return common.ra8_mstp_disable(sci_mstp_id(channel));
    }
    pub fn brr(_: Hw, pclk_hz: u32, baud: u32) u8 {
        return sci_brr(pclk_hz, baud);
    }
    pub fn ccr1(_: Hw, cfg: *const anyopaque) u32 {
        return sci_ccr1(cfg);
    }
    pub fn ccr2(_: Hw, cfg: *const anyopaque) u32 {
        return sci_ccr2(cfg);
    }
    pub fn ccr3(_: Hw, cfg: *const anyopaque) u32 {
        return sci_ccr3(cfg);
    }
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
    pub const infoVal = common.Log(tag).infoVal;
};

pub fn ra8_sci_init(channel: u8, cfg: ?*const anyopaque) u16 {
    return sci.init(Hw{}, &ra8_sci_state_ptr().*, channel, cfg);
}

pub fn ra8_sci_deinit(channel: u8) u16 {
    return sci.deinit(Hw{}, &ra8_sci_state_ptr().*, channel);
}

pub fn ra8_sci_putc_polling(channel: u8, byte: u8) u16 {
    return sci.putcPolling(Hw{}, channel, byte);
}

pub fn ra8_sci_getc_polling(channel: u8, out_byte: ?*u8) u16 {
    return sci.getcPolling(Hw{}, channel, out_byte);
}

pub fn ra8_sci_write_polling(channel: u8, data: ?[*]const u8, len: u32) u16 {
    return sci.writePolling(Hw{}, channel, data, len);
}

pub fn ra8_sci_flush(channel: u8) u16 {
    return sci.flush(Hw{}, channel);
}

pub fn ra8_sci_set_baud(channel: u8, baud: u32, pclk_hz: u32) u16 {
    return sci.setBaud(Hw{}, channel, baud, pclk_hz);
}

pub fn ra8_sci_write(channel: u8, data: ?[*]const u8, len: u32) u16 {
    return sci.writeAsync(Hw{}, &ra8_sci_state_ptr().*, channel, data, len);
}

pub fn ra8_sci_read(channel: u8, buf: ?[*]u8, len: u32) u16 {
    return sci.readAsync(Hw{}, &ra8_sci_state_ptr().*, channel, buf, len);
}

pub fn ra8_sci_abort(channel: u8, direction: u8) u16 {
    return sci.abort(Hw{}, &ra8_sci_state_ptr().*, channel, direction);
}

pub fn ra8_sci_read_stop(channel: u8, remaining: ?*u32) u16 {
    return sci.readStop(Hw{}, &ra8_sci_state_ptr().*, channel, remaining);
}

pub fn ra8_sci_receive_suspend(channel: u8) u16 {
    return sci.receiveSuspend(Hw{}, channel);
}

pub fn ra8_sci_receive_resume(channel: u8) u16 {
    return sci.receiveResume(Hw{}, channel);
}
