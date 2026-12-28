//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `sci_lin` (kept external symbols only; pure-Zig implementation in `direct/sci_lin.zig`).

const impl = @import("direct/sci_lin.zig");
const lin = @import("internal/sci_lin.zig");

export fn ra8_sci_lin_init(channel: u8, cfg: ?*const lin.Cfg) u16 {
    return impl.ra8_sci_lin_init(channel, cfg);
}

export fn ra8_sci_lin_send_header(channel: u8, id: u8) u16 {
    return impl.ra8_sci_lin_send_header(channel, id);
}

export fn ra8_sci_lin_send_response(channel: u8, mode: u8, p: u8, data: ?[*]const u8, len: u8) u16 {
    return impl.ra8_sci_lin_send_response(channel, mode, p, data, len);
}

export fn ra8_sci_lin_pid(id: u8) u8 {
    return impl.ra8_sci_lin_pid(id);
}
