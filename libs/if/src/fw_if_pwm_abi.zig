//! C ABI membrane for `fw_if_pwm.h`: delegates to `fw_if_api.pwm`.

const api = @import("fw_if_api");
const impl = api.pwm;
const Err = api.err.Err;

pub const Duty = impl.Duty;
pub const Polarity = impl.Polarity;
pub const Ch = impl.Ch;
pub const Caps = impl.Caps;
pub const Iface = impl.Iface;
pub const Pwm = impl.Pwm;

pub export fn fw_pwm_bind(pwm: ?*Pwm, iface: ?*const Iface, ctx: ?*anyopaque) callconv(.c) Err {
    return impl.bind(pwm, iface, ctx);
}

pub export fn fw_pwm_get_caps(pwm: ?*const Pwm, out: ?*Caps) callconv(.c) Err {
    return impl.getCaps(pwm, out);
}

pub export fn fw_pwm_open(pwm: ?*const Pwm, ch: Ch, period: u32, pol: u8) callconv(.c) Err {
    return impl.open(pwm, ch, period, pol);
}

pub export fn fw_pwm_close(pwm: ?*const Pwm, ch: Ch) callconv(.c) Err {
    return impl.close(pwm, ch);
}

pub export fn fw_pwm_start(pwm: ?*const Pwm, ch: Ch) callconv(.c) Err {
    return impl.start(pwm, ch);
}

pub export fn fw_pwm_stop(pwm: ?*const Pwm, ch: Ch) callconv(.c) Err {
    return impl.stop(pwm, ch);
}

pub export fn fw_pwm_set_period(pwm: ?*const Pwm, ch: Ch, period: u32) callconv(.c) Err {
    return impl.setPeriod(pwm, ch, period);
}

pub export fn fw_pwm_set_duty(pwm: ?*const Pwm, ch: Ch, duty: u32) callconv(.c) Err {
    return impl.setDuty(pwm, ch, duty);
}
