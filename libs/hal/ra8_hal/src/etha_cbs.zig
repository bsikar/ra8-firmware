//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `etha_cbs` forwarding to `direct/etha_cbs.zig`.

const impl = @import("direct/etha_cbs.zig");
const cbs = @import("internal/etha_cbs.zig");

export fn ra8_etha_configure_cbs(p: u8, tc: u8, enable: u8, param: ?*const cbs.Param) u16 {
    return impl.ra8_etha_configure_cbs(p, tc, enable, param);
}

export fn ra8_etha_get_cbs_state(p: u8, tc: u8, enabled: ?*u8, gate_open: ?*u8, oper_param: ?*cbs.Param) u16 {
    return impl.ra8_etha_get_cbs_state(p, tc, enabled, gate_open, oper_param);
}

export fn ra8_etha_read_stats(p: u8, out: ?*cbs.Counters) u16 {
    return impl.ra8_etha_read_stats(p, out);
}

export fn ra8_etha_clear_stats(p: u8) u16 {
    return impl.ra8_etha_clear_stats(p);
}
