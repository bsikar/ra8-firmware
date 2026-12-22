//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI entry points for host filesystem, standard streams, and arena composition.

const impl = @import("host_impl.zig");
const t = @import("posix_types.zig");

pub export fn ra8_host_open(
    host_opt: ?*t.ra8_host_t,
    cfg_opt: ?*const t.ra8_host_cfg_t,
) callconv(.c) t.ra8_err_t {
    return impl.open(host_opt, cfg_opt);
}

pub export fn ra8_host_close(host_opt: ?*t.ra8_host_t) callconv(.c) t.ra8_err_t {
    return impl.close(host_opt);
}
