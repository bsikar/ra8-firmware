//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneers: secure-side watchdog arm + refresh.

const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_wdt_cfg = abi.WdtCfg{
    .timeout = 0, // k_ra8_wdt_timeout_1024
    .clock_div = 1, // k_ra8_wdt_clkdiv_4
    .window_start = 3, // k_ra8_wdt_window_start_100
    .window_end = 3, // k_ra8_wdt_window_end_0
    .on_expiry = 0, // k_ra8_wdt_on_expiry_nmi
    .stop_in_sleep = 1, // k_ra8_wdt_sleep_stop_count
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
