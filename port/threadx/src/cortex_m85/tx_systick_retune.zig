//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Implementation of the ThreadX SysTick kernel-tick retune
//! (`port/threadx/inc/ra8_threadx.h`).
//!
//! `ra8_threadx_systick_reload_for` derives the SYST_RVR reload from the live
//! core clock, read through the `fw_if_clock` handle the app bound, and the
//! kernel tick rate; `ra8_threadx_systick_retune` then programs it through the
//! shared `ra8_core` / `arch` SysTick timebase primitive (`ra8_systick_set_reload`).

const std = @import("std");

const tag: [*:0]const u8 = "TX_SYST";

/// ThreadX kernel tick rate (mirrors `TX_TIMER_TICKS_PER_SECOND` in `tx_user.h`).
pub const threadx_tick_hz: u32 = 1000;

/// Architectural 24-bit ceiling of Cortex-M `SYST_RVR`.
pub const systick_reload_max: u32 = 0x00FF_FFFF;

/// `k_fw_clock_module_core` from `libs/if/inc/fw_if_clock.h`.
const fw_clock_module_core: u8 = 1;

/// `ra8_err_t` codes (`uint16_t`-backed in `libs/ra8_core/inc/ra8_err.h`).
const Err = struct {
    const ok: u16 = 0;
    const invalid_arg: u16 = 0x103;
    const not_initialized: u16 = 0x10F;
    const out_of_range: u16 = 0x208;
    const null_ptr: u16 = 0x504;
};

/// `fw_clock_module_t` from `libs/if/inc/fw_if_clock.h`.
pub const ClockModule = extern struct {
    kind: u8,
    index: u8,
};

/// `fw_clock_t` from `libs/if/inc/fw_if_clock.h`.
pub const Clock = extern struct {
    iface: ?*const anyopaque,
    ctx: ?*anyopaque,
    bound: bool,
};

comptime {
    std.debug.assert(@sizeOf(ClockModule) == 2);
    std.debug.assert(@sizeOf(bool) == 1);
}

extern fn fw_clock_rate_for(clk: ?*const Clock, module: ClockModule, out_hz: ?*u32) callconv(.c) u16;
extern fn ra8_systick_set_reload(reload: u32) callconv(.c) u16;
extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
extern fn ra8_log_emit_info_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void;

/// Clock handle the app bound, read by `ra8_threadx_systick_retune`.
var s_clk: ?*const Clock = null;

/// Bind the `fw_if_clock` handle used to query the live core frequency.
pub export fn ra8_threadx_clock_bind(clk: ?*const Clock) callconv(.c) u16 {
    const handle = clk orelse {
        ra8_log_emit_error(tag, "clock_bind: clk is NULL");
        return Err.null_ptr;
    };
    if (!handle.bound) {
        ra8_log_emit_error(tag, "clock_bind: handle is not bound");
        return Err.not_initialized;
    }
    s_clk = handle;
    return Err.ok;
}

/// Compute the 24-bit `SYST_RVR` reload for `cpuclk_hz` and `tick_hz`.
pub export fn ra8_threadx_systick_reload_for(
    cpuclk_hz: u32,
    tick_hz: u32,
    out_reload: ?*u32,
) callconv(.c) u16 {
    const out = out_reload orelse {
        ra8_log_emit_error(tag, "out_reload is NULL");
        return Err.null_ptr;
    };

    if (cpuclk_hz == 0 or tick_hz == 0) {
        ra8_log_emit_error(tag, "cpuclk_hz / tick_hz must be non-zero");
        return Err.invalid_arg;
    }

    const ticks = cpuclk_hz / tick_hz;
    if (ticks == 0) {
        ra8_log_emit_error(tag, "cpuclk_hz below one tick period");
        return Err.invalid_arg;
    }

    const reload = ticks - 1;
    if (reload > systick_reload_max) {
        ra8_log_emit_error(tag, "reload exceeds 24-bit SysTick range");
        return Err.out_of_range;
    }

    out.* = reload;
    return Err.ok;
}

/// Reprogram SysTick reload from the live CPUCLK0 rate of the bound clock.
pub export fn ra8_threadx_systick_retune() callconv(.c) u16 {
    const clk = s_clk orelse {
        ra8_log_emit_error(tag, "no clock handle bound; call ra8_threadx_clock_bind first");
        return Err.not_initialized;
    };

    const clk_core = ClockModule{ .kind = fw_clock_module_core, .index = 0 };
    var cpuclk_hz: u32 = 0;
    const rate_err = fw_clock_rate_for(clk, clk_core, &cpuclk_hz);
    if (rate_err != Err.ok) {
        ra8_log_emit_error(tag, "core rate query failed");
        return rate_err;
    }

    var reload: u32 = 0;
    const reload_err = ra8_threadx_systick_reload_for(cpuclk_hz, threadx_tick_hz, &reload);
    if (reload_err != Err.ok) {
        ra8_log_emit_error(tag, "SysTick reload computation failed");
        return reload_err;
    }

    const set_err = ra8_systick_set_reload(reload);
    if (set_err != Err.ok) {
        ra8_log_emit_error(tag, "SysTick reload program failed");
        return set_err;
    }

    ra8_log_emit_info_val(tag, "systick retuned reload", reload);
    return Err.ok;
}
