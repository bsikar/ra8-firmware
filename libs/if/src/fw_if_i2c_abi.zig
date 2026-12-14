//! C ABI membrane for `fw_if_i2c.h`: delegates to `fw_if_api.i2c`.

const api = @import("fw_if_api");
const impl = api.i2c;
const Err = api.err.Err;

pub const Speed = impl.Speed;
pub const Config = impl.Config;
pub const Iface = impl.Iface;
pub const I2c = impl.I2c;

pub export fn fw_i2c_bind(bus: ?*I2c, iface: ?*const Iface, ctx: ?*anyopaque) callconv(.c) Err {
    return impl.bind(bus, iface, ctx);
}

pub export fn fw_i2c_configure(bus: ?*const I2c, bus_index: u8, cfg: Config) callconv(.c) Err {
    return impl.configure(bus, bus_index, cfg);
}

pub export fn fw_i2c_write(bus: ?*const I2c, bus_index: u8, target: u8, bytes: ?[*]const u8, len: usize) callconv(.c) Err {
    return impl.write(bus, bus_index, target, bytes, len);
}

pub export fn fw_i2c_read(bus: ?*const I2c, bus_index: u8, target: u8, out: ?[*]u8, len: usize) callconv(.c) Err {
    return impl.read(bus, bus_index, target, out, len);
}
