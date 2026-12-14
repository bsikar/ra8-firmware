//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_net_pal` (zero `export fn` emissions).

pub const abi = struct {
    pub extern fn ra8_net_pal_send_frame(frame: [*]const u8, len: u16) callconv(.c) u16;
    pub extern fn ra8_net_pal_recv_frame(out_buf: [*]u8, inout_len: *u16) callconv(.c) u16;
};
