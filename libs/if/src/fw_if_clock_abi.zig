//! C ABI membrane for `fw_if_clock.h`: delegates to `fw_if_api.clock`.

const api = @import("fw_if_api");
const impl = api.clock;
const Err = api.err.Err;

pub const ModuleKind = impl.ModuleKind;
pub const Module = impl.Module;
pub const Iface = impl.Iface;
pub const Clock = impl.Clock;

pub export fn fw_clock_bind(clk: ?*Clock, iface: ?*const Iface, ctx: ?*anyopaque) callconv(.c) Err {
    return impl.bind(clk, iface, ctx);
}

pub export fn fw_clock_rate_for(clk: ?*const Clock, module: Module, out_hz: ?*u32) callconv(.c) Err {
    return impl.rateFor(clk, module, out_hz);
}

pub export fn fw_clock_require(
    clk: ?*const Clock,
    module: Module,
    min_hz: u32,
    out_hz: ?*u32,
) callconv(.c) Err {
    return impl.require(clk, module, min_hz, out_hz);
}

pub export fn fw_clock_enable(clk: ?*const Clock, module: Module) callconv(.c) Err {
    return impl.enable(clk, module);
}

pub export fn fw_clock_disable(clk: ?*const Clock, module: Module) callconv(.c) Err {
    return impl.disable(clk, module);
}

pub export fn fw_clock_has_module(
    clk: ?*const Clock,
    module: Module,
    out_present: ?*bool,
) callconv(.c) Err {
    return impl.hasModule(clk, module, out_present);
}
