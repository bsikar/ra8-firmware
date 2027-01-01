//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-focused unit tests for libs/security/ra8_nsc/src/ra8_nsc_periph_init.zig.
//! MSTP fault injection + ordered s_initialized latch idempotency vectors.
//!
//! Note (W5B/W5C): Wave 5A migrated `ra8_nsc_periph_init.zig` to direct Zig
//! `hal.abi.ra8_{pwr,isr,dma}_init` calls, so legacy `-Wl,--wrap=` link-time
//! interposition (`__real_*`/`__wrap_*`) was removed. If per-dependency fault
//! injection for `pwr`/`isr`/`dma` init is still desired, add a Zig DI
//! hook seam in `libs/security/ra8_nsc/src/ra8_nsc_periph_init.zig` in W5C.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const ra8_nsc = @import("ra8_nsc");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
}

test "ra8_nsc_periph_init: MSTP fault on first call" {
    prep();
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_wait(&ra8_regs.mstp.ra8_mstp().*.MSTPCRA));
    try std.testing.expectEqual(fw_err.hw_init_failed, ra8_nsc.ra8_nsc_periph_init());
    mocks.ra8_fake_mmio_reset();
}

test "ra8_nsc_periph_init: success and s_initialized idempotency" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_periph_init());
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_periph_init());
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_periph_init());
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_periph_init());
}

test "REQ-PORT-009 ra8_nsc_periph_init: post-latch calls bypass MSTP wait faults" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_periph_init());
    // Once s_initialized is latched, subsequent calls return ok immediately even if MSTP wait would fault.
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_wait(&ra8_regs.mstp.ra8_mstp().*.MSTPCRA));
    defer mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_periph_init());
}
