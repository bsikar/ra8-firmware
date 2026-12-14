//! C ABI membrane for `fw_if_rng.h`: delegates to `fw_if_api.rng`.

const api = @import("fw_if_api");
const impl = api.rng;
const Err = api.err.Err;

pub const Iface = impl.Iface;
pub const Rng = impl.Rng;

pub export fn fw_rng_bind(rng: ?*Rng, iface: ?*const Iface, ctx: ?*anyopaque) callconv(.c) Err {
    return impl.bind(rng, iface, ctx);
}

pub export fn fw_rng_bytes(rng: ?*const Rng, out: ?[*]u8, len: usize) callconv(.c) Err {
    return impl.bytes(rng, out, len);
}

pub export fn fw_rng_ready(rng: ?*const Rng, out_ready: ?*bool) callconv(.c) Err {
    return impl.ready(rng, out_ready);
}
