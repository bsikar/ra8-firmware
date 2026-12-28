//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HIL gate for ra8_reset -- software-reset round-trip.
//! [Ring 6 / APP] {World: S}

const core = @import("fw_core");
const hal = @import("ra8_hal");

const k_ra8_ok: u32 = core.err.ok;
const k_ra8_err_invalid_state: u32 = core.err.invalid_state;
const k_ra8_reset_cause_unknown: u8 = 0;
const k_ra8_reset_cause_software: u8 = 13;

const k_reset_cause_cpu_hz_at_reset: u32 = 8400000;
const k_reset_cause_settle_ms: u32 = 200;
const k_reset_cause_loop_period_ms: u32 = 50;

pub export var g_reset_cause_loop: u32 = 0;
pub export var g_reset_cause_initial: u32 = 0;

extern fn ra8_reset_software_reset() callconv(.c) void;
extern fn ra8_fatal_error(tag: [*:0]const u8, msg: [*:0]const u8, err: u32) callconv(.c) noreturn;

fn requireOk(err: u32, label: [:0]const u8) void {
    if (err != k_ra8_ok) ra8_fatal_error("BOOT", label.ptr, err);
}

pub fn main() void {
    requireOk(core.time.init(k_reset_cause_cpu_hz_at_reset), "time_init");
    hal.isr.enableGlobals();
    requireOk(hal.abi.ra8_reset_init(), "reset_init");

    var cause: u8 = k_ra8_reset_cause_unknown;
    requireOk(hal.abi.ra8_reset_get_cause(&cause), "reset_get_cause");
    const init_post: *volatile u32 = &g_reset_cause_initial;
    init_post.* = cause;
    core.log.emitInfoVal("reset_cause_demo", "boot cause", cause);

    if (cause != k_ra8_reset_cause_software) {
        core.time.delayMs(k_reset_cause_settle_ms);
        ra8_reset_software_reset();
        ra8_fatal_error("BOOT", "software_reset returned", k_ra8_err_invalid_state);
    }

    const loop_post: *volatile u32 = &g_reset_cause_loop;
    while (true) {
        loop_post.* += 1;
        core.time.delayMs(k_reset_cause_loop_period_ms);
    }
}
