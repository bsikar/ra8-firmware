//! C ABI membrane for `fw_if_dma.h`: delegates to `fw_if_api.dma`.

const api = @import("fw_if_api");
const impl = api.dma;
const Err = api.err.Err;

pub const Direction = impl.Direction;
pub const Width = impl.Width;
pub const Config = impl.Config;
pub const Iface = impl.Iface;
pub const Dma = impl.Dma;

pub export fn fw_dma_bind(dma: ?*Dma, iface: ?*const Iface, ctx: ?*anyopaque) callconv(.c) Err {
    return impl.bind(dma, iface, ctx);
}

pub export fn fw_dma_configure(dma: ?*const Dma, chan: u8, cfg: Config) callconv(.c) Err {
    return impl.configure(dma, chan, cfg);
}

pub export fn fw_dma_transfer(dma: ?*const Dma, chan: u8, src: ?*const anyopaque, dst: ?*anyopaque, len: usize) callconv(.c) Err {
    return impl.transfer(dma, chan, src, dst, len);
}
