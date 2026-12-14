//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_wdt_supervisor` (zero `export fn` emissions).

pub const abi = struct {
    pub extern fn ra8_wdt_supervisor_init(cfg: ?*const anyopaque) callconv(.c) u16;
    pub extern fn ra8_wdt_supervisor_deinit() callconv(.c) u16;
    pub extern fn ra8_wdt_supervisor_register_thread(name: ?[*:0]const u8, timeout_ms: u32, out_handle: ?*u8) callconv(.c) u16;
    pub extern fn ra8_wdt_supervisor_checkin(handle: u8) callconv(.c) u16;
    pub extern fn ra8_wdt_supervisor_start() callconv(.c) u16;
    pub extern fn ra8_wdt_supervisor_tick(out_did_refresh: ?*bool) callconv(.c) u16;
    pub extern fn ra8_wdt_supervisor_thread_count() callconv(.c) u8;
};
