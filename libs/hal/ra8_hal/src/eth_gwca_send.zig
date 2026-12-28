//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `eth_gwca_send` forwarding to `direct/eth_gwca_send.zig`.

const impl = @import("direct/eth_gwca_send.zig");
const recv = @import("internal/eth_gwca_recv.zig");

export fn ra8_eth_gwca_default_send(state: ?*recv.DefaultState, frame: ?[*]const u8, len: u32) u16 {
    return impl.ra8_eth_gwca_default_send(state, frame, len);
}
