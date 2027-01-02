//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HIL gate for ra8_reset -- software-reset round-trip.
//! [Ring 6 / APP] {World: S}

const core = @import("fw_core");
const hal = @import("ra8_hal");

const ra8_reset_cause_unknown: u8 = 0;
const ra8_reset_cause_software: u8 = 13;

const reset_cause_cpu_hz_at_reset: u32 = 8400000;
const reset_cause_settle_ms: u32 = 200;
const reset_cause_loop_period_ms: u32 = 50;

pub export var g_reset_cause_loop: u32 = 0;
pub export var g_reset_cause_initial: u32 = 0;
pub export var g_reset_cause_err: u32 = 0;

const ra8_reset_software_reset = hal.direct.ra8_reset_software_reset;
fn recordErr() void {
    const err_ptr: *volatile u32 = &g_reset_cause_err;
    err_ptr.* +%= 1;
}

fn requireOk(err: u32, label: []const u8) void {
    if (err != core.err.ok) {
        recordErr();
        core.Assert.fatalCompat().fail("BOOT", label, err);
    }
}

pub fn main() void {
    requireOk(core.time.init(reset_cause_cpu_hz_at_reset), "time_init");
    hal.isr.enableGlobals();
    requireOk(hal.abi.ra8_reset_init(), "reset_init");

    var cause: u8 = ra8_reset_cause_unknown;
    requireOk(hal.abi.ra8_reset_get_cause(&cause), "reset_get_cause");
    const init_post: *volatile u32 = &g_reset_cause_initial;
    init_post.* = cause;
    core.log.emitInfoVal("reset_cause_demo", "boot cause", cause);

    if (cause != ra8_reset_cause_software) {
        core.time.delayMs(reset_cause_settle_ms);
        ra8_reset_software_reset();
        recordErr();
        core.Assert.fatalCompat().fail("BOOT", "software_reset returned", core.err.invalid_state);
    }
    if (init_post.* != ra8_reset_cause_software) {
        recordErr();
    }

    const loop_post: *volatile u32 = &g_reset_cause_loop;
    while (true) {
        loop_post.* += 1;
        core.time.delayMs(reset_cause_loop_period_ms);
    }
}
