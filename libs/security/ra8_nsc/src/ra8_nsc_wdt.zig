//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneers: secure-side watchdog arm + refresh.

const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_wdt_cfg = abi.WdtCfg{
    .timeout = 0, // timeout 1024 cycles
    .clock_div = 1, // clock div 4
    .window_start = 3, // window start 100%
    .window_end = 3, // window end 0%
    .on_expiry = 0, // on expiry NMI
    .stop_in_sleep = 1, // stop count in sleep
};

const hal_abi = @import("ra8_hal").abi;
fn ra8_wdt_init(cfg: *const abi.WdtCfg) abi.Err {
    return hal_abi.ra8_wdt_init(cfg);
}
const ra8_wdt_refresh_deferred = hal_abi.ra8_wdt_refresh_deferred;

// Permanent TrustZone CMSE NSC entry veneer(s) (AAPCS across SG gateway).
pub fn wdtStart() callconv(.c) abi.Err {
    return ra8_wdt_init(&s_wdt_cfg);
}

pub fn wdtRefresh() callconv(.c) void {
    ra8_wdt_refresh_deferred();
}

comptime {
    cmse.exportVeneer("ra8_nsc_wdt_start", &wdtStart, .u16_err);
    cmse.exportVeneer("ra8_nsc_wdt_refresh", &wdtRefresh, .void_ret);
}
