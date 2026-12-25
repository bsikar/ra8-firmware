//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_eth_gwca_rx_frame (RA8FW-856). Logic lives in
//! internal/eth_gwca_rx.zig; the slot search is the existing
//! ra8_eth_gwca_find_slot export (src/eth_gwca_queue.zig).

const common = @import("hal_common.zig");
const q = @import("internal/eth_gwca_queue.zig");
const rx = @import("internal/eth_gwca_rx.zig");

const tag = "ETHGWC";

const ra8_eth_gwca_find_slot = @import("eth_gwca_queue.zig").ra8_eth_gwca_find_slot;
extern fn ra8_cache_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) u16;
extern fn ra8_cache_dcache_invalidate_by_addr(addr: ?*const anyopaque, size: u32) u16;

const Hw = struct {
    pub fn findSlot(_: Hw, chain: [*]volatile q.Desc, depth: u32, dt: u8, start: u32, out: *u32) u16 {
        return ra8_eth_gwca_find_slot(chain, depth, dt, start, out);
    }
    pub fn dcacheClean(_: Hw, addr: ?*const anyopaque, size: u32) u16 {
        return ra8_cache_dcache_clean_by_addr(addr, size);
    }
    pub fn dcacheInvalidate(_: Hw, addr: ?*const anyopaque, size: u32) u16 {
        return ra8_cache_dcache_invalidate_by_addr(addr, size);
    }
    pub fn dsb(_: Hw) void {
        common.dsb();
    }
    pub fn nullPtr(_: Hw, msg: [*:0]const u8) u16 {
        common.ra8_log_emit_error(tag, msg);
        return q.null_ptr;
    }
};

export fn ra8_eth_gwca_rx_frame(
    chain: ?[*]volatile q.Desc,
    ring_depth: u32,
    head_idx: ?*u32,
    out_frame: ?[*]u8,
    out_capacity: u32,
    slot_bytes: u32,
    out_len: ?*u32,
) u16 {
    return rx.rxFrame(Hw{}, chain, ring_depth, head_idx, out_frame, out_capacity, slot_bytes, out_len);
}
