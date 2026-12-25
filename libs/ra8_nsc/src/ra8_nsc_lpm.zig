//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneers: Secure ULPT0-timed deep-idle / Software Standby gateway.

const nsc_options = @import("nsc_options");
const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_tag: [*:0]const u8 = "NSCLPM";

const k_ra8_lpm_dcssmode_128us: u8 = 1;
const k_ra8_lpm_ss2lp_default: u8 = 0;
const k_ra8_lpm_ulpt_default_isr_prio: u8 = 4;

const hal_abi = @import("ra8_hal").abi;
const board_abi = @import("ra8_board_ek_ra8d2").abi;
const ra8_lpm_prcr_unlock = hal_abi.ra8_lpm_prcr_unlock;
const ra8_lpm_prcr_relock = hal_abi.ra8_lpm_prcr_relock;
fn ra8_lpm_init(cfg: *const abi.LpmConfig) abi.Err {
    return hal_abi.ra8_lpm_init(cfg);
}
const ra8_lpm_ulpt_wake_prepare = hal_abi.ra8_lpm_ulpt_wake_prepare;
const ra8_lpm_ulpt_ms_to_ticks = hal_abi.ra8_lpm_ulpt_ms_to_ticks;
const ra8_lpm_ulpt_standby_ticks = hal_abi.ra8_lpm_ulpt_standby_ticks;
const ra8_lpm_ulpt_wake_disarm = hal_abi.ra8_lpm_ulpt_wake_disarm;
fn ra8_board_uart_console_flush() abi.Err {
    return board_abi.ra8_board_uart_console_flush();
}

var s_nsc_lpm_ready: bool = false;
var s_nsc_lpm_wake_count: u32 = 0;

fn flushConsole() void {
    if (nsc_options.app_uart_log) {
        _ = ra8_board_uart_console_flush();
    }
}

fn idlePrepare() callconv(.c) abi.Err {
    if (s_nsc_lpm_ready) return abi.k_ra8_ok;

    const cfg = abi.LpmConfig{
        .io_port_keep = false,
        .opa_bus_keep = true,
        .sscr_fast_return = false,
        .dcdc_softstart = k_ra8_lpm_dcssmode_128us,
        .sscr_low_power = k_ra8_lpm_ss2lp_default,
    };

    const err = ra8_lpm_prcr_unlock();
    if (err != abi.k_ra8_ok) return err;
    const init_err = ra8_lpm_init(&cfg);
    const relock_err = ra8_lpm_prcr_relock();
    if (init_err != abi.k_ra8_ok) return init_err;
    if (relock_err != abi.k_ra8_ok) return relock_err;

    const wake_err = ra8_lpm_ulpt_wake_prepare(null, null, k_ra8_lpm_ulpt_default_isr_prio);
    if (wake_err != abi.k_ra8_ok) return wake_err;

    s_nsc_lpm_ready = true;
    return abi.k_ra8_ok;
}

fn standbyMs(period_ms: u32) callconv(.c) abi.Err {
    var ticks: u32 = 0;
    var err = ra8_lpm_ulpt_ms_to_ticks(period_ms, &ticks);
    if (err != abi.k_ra8_ok) return err;

    if (!s_nsc_lpm_ready) {
        err = idlePrepare();
        if (err != abi.k_ra8_ok) return err;
    }

    flushConsole();

    err = ra8_lpm_ulpt_standby_ticks(ticks);
    if (err != abi.k_ra8_ok) return err;

    s_nsc_lpm_wake_count +%= 1;
    return abi.k_ra8_ok;
}

fn idleDisarm() callconv(.c) abi.Err {
    s_nsc_lpm_ready = false;
    return ra8_lpm_ulpt_wake_disarm();
}

fn getWakeCount(out_count: ?*u32) callconv(.c) abi.Err {
    const dst = out_count orelse {
        abi.ra8_log_emit_error(s_tag, "lpm_get_wake_count: out_count");
        return abi.k_ra8_err_null_ptr;
    };
    if (!cmse.nsRangeRW(dst, @sizeOf(u32))) return abi.k_ra8_err_invalid_arg;
    const local_count = s_nsc_lpm_wake_count;
    dst.* = local_count;
    return abi.k_ra8_ok;
}

comptime {
    cmse.exportVeneer("ra8_nsc_lpm_standby_ms", &standbyMs, .u16_err);
    if (nsc_options.full_nsc_surface) {
        cmse.exportVeneer("ra8_nsc_lpm_idle_prepare", &idlePrepare, .u16_err);
        cmse.exportVeneer("ra8_nsc_lpm_idle_disarm", &idleDisarm, .u16_err);
        cmse.exportVeneer("ra8_nsc_lpm_get_wake_count", &getWakeCount, .u16_err);
    }
}
