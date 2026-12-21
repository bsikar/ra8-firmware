//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_tz_secure_boot` (zero `export fn` emissions).

pub const abi = struct {
    pub extern fn ra8_tz_partition_apply(partition: ?*const anyopaque) callconv(.c) u16;
    pub extern fn ra8_tz_psar_set_ns(psar_addr: usize, ns_mask: u32, out_seen: ?*u32) callconv(.c) u16;
    pub extern fn ra8_tz_secure_boot_jump_ns(ns_vector_table: ?[*]const u32) callconv(.c) u16;
};
