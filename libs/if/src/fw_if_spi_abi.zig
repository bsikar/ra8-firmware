//! C ABI membrane for `fw_if_spi.h`: delegates to `fw_if_api.spi`.

const api = @import("fw_if_api");
const impl = api.spi;
const Err = api.err.Err;

pub const Mode = impl.Mode;
pub const Config = impl.Config;
pub const Iface = impl.Iface;
pub const Spi = impl.Spi;

pub export fn fw_spi_bind(dev: ?*Spi, iface: ?*const Iface, ctx: ?*anyopaque) callconv(.c) Err {
    return impl.bind(dev, iface, ctx);
}

pub export fn fw_spi_configure(dev: ?*const Spi, dev_index: u8, cfg: Config) callconv(.c) Err {
    return impl.configure(dev, dev_index, cfg);
}

pub export fn fw_spi_write(dev: ?*const Spi, dev_index: u8, bytes: ?[*]const u8, len: usize) callconv(.c) Err {
    return impl.write(dev, dev_index, bytes, len);
}

pub export fn fw_spi_exchange(dev: ?*const Spi, dev_index: u8, tx: ?[*]const u8, rx: ?[*]u8, len: usize) callconv(.c) Err {
    return impl.exchange(dev, dev_index, tx, rx, len);
}
