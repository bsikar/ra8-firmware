//! C ABI membrane for `fw_if_gpio.h`: delegates to `fw_if_api.gpio`.

const api = @import("fw_if_api");
const impl = api.gpio;
const Err = api.err.Err;

pub const Direction = impl.Direction;
pub const Pull = impl.Pull;
pub const PinCfg = impl.PinCfg;
pub const Iface = impl.Iface;
pub const Gpio = impl.Gpio;

pub export fn fw_gpio_bind(gpio: ?*Gpio, iface: ?*const Iface, ctx: ?*anyopaque) callconv(.c) Err {
    return impl.bind(gpio, iface, ctx);
}

pub export fn fw_gpio_configure(gpio: ?*const Gpio, pin: u16, cfg: PinCfg) callconv(.c) Err {
    return impl.configure(gpio, pin, cfg);
}

pub export fn fw_gpio_write(gpio: ?*const Gpio, pin: u16, value: bool) callconv(.c) Err {
    return impl.write(gpio, pin, value);
}

pub export fn fw_gpio_read(gpio: ?*const Gpio, pin: u16, out_value: ?*bool) callconv(.c) Err {
    return impl.read(gpio, pin, out_value);
}
