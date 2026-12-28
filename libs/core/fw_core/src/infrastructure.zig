//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig infrastructure bring-up unit (zero `export fn`, zero `extern fn`).

const canary = @import("infrastructure_canary");
const pin_validator = @import("pin_validator");

const err_ok: u16 = 0;
const err_corrupt: u16 = 0x506;

pub fn init() void {
    pin_validator.reset();
    canary.seed();
}

pub fn stackCanaryCheck() u16 {
    return if (canary.intact()) err_ok else err_corrupt;
}
