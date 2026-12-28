//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `eth_gwca_recv` forwarding to `direct/eth_gwca_recv.zig`.

const impl = @import("direct/eth_gwca_recv.zig");
const r = @import("internal/eth_gwca_recv.zig");

export fn ra8_eth_gwca_default_recv(state: ?*r.DefaultState, out_frame: ?[*]u8, out_capacity: u32, out_len: ?*u32) u16 {
    return impl.ra8_eth_gwca_default_recv(state, out_frame, out_capacity, out_len);
}
