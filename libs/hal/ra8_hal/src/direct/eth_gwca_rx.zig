//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_eth_gwca_rx_frame (RA8FW-856). Logic lives in
//! internal/eth_gwca_rx.zig via hw_eth_gwca_rx.zig.

const q = @import("../internal/eth_gwca_queue.zig");
const hw = @import("../hw_eth_gwca_rx.zig");

pub fn ra8_eth_gwca_rx_frame(
    chain: ?[*]volatile q.Desc,
    ring_depth: u32,
    head_idx: ?*u32,
    out_frame: ?[*]u8,
    out_capacity: u32,
    slot_bytes: u32,
    out_len: ?*u32,
) u16 {
    return hw.rxFrame(chain, ring_depth, head_idx, out_frame, out_capacity, slot_bytes, out_len);
}
