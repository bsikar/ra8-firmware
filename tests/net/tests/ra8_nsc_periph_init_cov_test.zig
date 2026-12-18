//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-focused unit tests for libs/ra8_nsc/src/ra8_nsc_periph_init.c.
//! Link-wrapped fault tests + ordered s_initialized latch MC/DC vectors.

const std = @import("std");
const c = @import("net_test_compat");

const DepFault = enum(u8) {
    none = 0,
    pwr,
    isr,
    dma,
};

var s_dep_fault: DepFault = .none;

extern "c" fn __real_ra8_pwr_init() c.ra8_err_t;
extern "c" fn __real_ra8_isr_init() c.ra8_err_t;
extern "c" fn __real_ra8_dma_init() c.ra8_err_t;

export fn __wrap_ra8_pwr_init() callconv(.c) c.ra8_err_t {
    return if (s_dep_fault == .pwr) c.k_ra8_err_hw_timeout else __real_ra8_pwr_init();
}

export fn __wrap_ra8_isr_init() callconv(.c) c.ra8_err_t {
    return if (s_dep_fault == .isr) c.k_ra8_err_hw_timeout else __real_ra8_isr_init();
}

export fn __wrap_ra8_dma_init() callconv(.c) c.ra8_err_t {
    return if (s_dep_fault == .dma) c.k_ra8_err_hw_timeout else __real_ra8_dma_init();
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    s_dep_fault = .none;
}

fn testMstpFaultFirstCall() !void {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&c.ra8_mstp().*.MSTPCRA));
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, c.ra8_nsc_periph_init());
    c.ra8_fake_mmio_reset();
}

fn testDepFaults() !void {
    const faults = [_]DepFault{ .pwr, .isr, .dma };
    for (faults) |fault| {
        prep();
        s_dep_fault = fault;
        try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, c.ra8_nsc_periph_init());
        s_dep_fault = .none;
    }
}

fn testSuccessAndIdempotency() !void {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_periph_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_periph_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_periph_init());
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_periph_init());
}

pub export fn main() callconv(.c) c_int {
    testMstpFaultFirstCall() catch return 1;
    testDepFaults() catch return 1;
    testSuccessAndIdempotency() catch return 1;
    return 0;
}
