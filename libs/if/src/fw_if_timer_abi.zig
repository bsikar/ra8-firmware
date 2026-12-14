//! C ABI membrane for `fw_if_timer.h`: delegates to `fw_if_api.timer`.

const api = @import("fw_if_api");
const impl = api.timer;
const Err = api.err.Err;

pub const Mode = impl.Mode;
pub const Ch = impl.Ch;
pub const Caps = impl.Caps;
pub const Iface = impl.Iface;
pub const Timer = impl.Timer;

pub export fn fw_timer_bind(tmr: ?*Timer, iface: ?*const Iface, ctx: ?*anyopaque) callconv(.c) Err {
    return impl.bind(tmr, iface, ctx);
}

pub export fn fw_timer_get_caps(tmr: ?*const Timer, out: ?*Caps) callconv(.c) Err {
    return impl.getCaps(tmr, out);
}

pub export fn fw_timer_open(tmr: ?*const Timer, ch: Ch, mode: u8, period: u32) callconv(.c) Err {
    return impl.open(tmr, ch, mode, period);
}

pub export fn fw_timer_close(tmr: ?*const Timer, ch: Ch) callconv(.c) Err {
    return impl.close(tmr, ch);
}

pub export fn fw_timer_start(tmr: ?*const Timer, ch: Ch) callconv(.c) Err {
    return impl.start(tmr, ch);
}

pub export fn fw_timer_stop(tmr: ?*const Timer, ch: Ch) callconv(.c) Err {
    return impl.stop(tmr, ch);
}

pub export fn fw_timer_set_period(tmr: ?*const Timer, ch: Ch, period: u32) callconv(.c) Err {
    return impl.setPeriod(tmr, ch, period);
}

pub export fn fw_timer_read(tmr: ?*const Timer, ch: Ch, out_counts: ?*u32) callconv(.c) Err {
    return impl.read(tmr, ch, out_counts);
}

pub export fn fw_timer_capture_read(tmr: ?*const Timer, ch: Ch, out_counts: ?*u32) callconv(.c) Err {
    return impl.captureRead(tmr, ch, out_counts);
}

pub export fn fw_timer_take_wrap(tmr: ?*const Timer, ch: Ch, out_wrapped: ?*bool) callconv(.c) Err {
    return impl.takeWrap(tmr, ch, out_wrapped);
}
