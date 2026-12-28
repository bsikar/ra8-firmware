//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for TrustZone dual-core NSC veneers (`ra8_nsc_dualcore`).

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");
const ra8_nsc = @import("ra8_nsc");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;

const t_cpu1_mram_base: usize = 0x020C0000;
const t_cpu1_stack_top: usize = 0x221A0000;
const t_sramsabar3_addr: usize = 0x4000840C;
const t_bussara_addr: usize = 0x40008100;
const t_ipcsar_addr: usize = 0x40008610;
const t_ipcpar_addr: usize = 0x40008614;
const t_pmsar0_addr: usize = 0x40400D30;
const t_pmsar6_addr: usize = 0x40400D48;
const t_ipc0_sta0_addr: usize = 0x400200C0;
const t_ipc1_iset0_addr: usize = 0x40020104;

fn seedValidCpu1Vectors() void {
    const vec: [*]volatile u32 = @ptrFromInt(t_cpu1_mram_base);
    vec[0] = @intCast(t_cpu1_stack_top);
    vec[1] = @intCast(t_cpu1_mram_base + 0x41);
}

fn armCpu1ReleaseOk() void {
    _ = hal.ipc.uninstallIsr(0);
    _ = hal.ipc.deinit(0);
    _ = hal.ipc.deinit(2);
    mocks.ra8_fake_mmap_reset();
}

test "ra8_nsc_dualcore: start_m33 guards" {
    armCpu1ReleaseOk();

    try std.testing.expectEqual(
        fw_err.invalid_arg,
        ra8_nsc.ra8_nsc_dualcore_start_m33(t_cpu1_mram_base + 4, t_cpu1_stack_top),
    );
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        ra8_nsc.ra8_nsc_dualcore_start_m33(t_cpu1_mram_base, t_cpu1_stack_top - 4),
    );

    // Blank vector table (all zeroes in fake MRAM) must return not_supported.
    try std.testing.expectEqual(
        fw_err.not_supported,
        ra8_nsc.ra8_nsc_dualcore_start_m33(t_cpu1_mram_base, t_cpu1_stack_top),
    );
}

test "ra8_nsc_dualcore: start_m33 configures SRAM3, IPC, and LED1" {
    armCpu1ReleaseOk();
    seedValidCpu1Vectors();

    try std.testing.expectEqual(
        fw_err.ok,
        ra8_nsc.ra8_nsc_dualcore_start_m33(t_cpu1_mram_base, t_cpu1_stack_top),
    );

    try std.testing.expectEqual(@as(u32, 0x00180000), @as(*const volatile u32, @ptrFromInt(t_sramsabar3_addr)).*);
    try std.testing.expectEqual(@as(u32, 0x00000001), @as(*const volatile u32, @ptrFromInt(t_bussara_addr)).*);
    try std.testing.expectEqual(@as(u32, 0x00050000), @as(*const volatile u32, @ptrFromInt(t_ipcsar_addr)).*);
    try std.testing.expectEqual(@as(u32, 0x00000000), @as(*const volatile u32, @ptrFromInt(t_ipcpar_addr)).*);
    try std.testing.expect((@as(*const volatile u16, @ptrFromInt(t_pmsar6_addr)).* & 0x0001) != 0);
}

test "ra8_nsc_dualcore: park_m85 timeout and IPC wake" {
    armCpu1ReleaseOk();
    seedValidCpu1Vectors();
    try std.testing.expectEqual(
        fw_err.ok,
        ra8_nsc.ra8_nsc_dualcore_start_m33(t_cpu1_mram_base, t_cpu1_stack_top),
    );

    var woken: u32 = 99;
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_dualcore_park_m85(4, null));
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_dualcore_park_m85(0, &woken));
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_dualcore_park_m85(5000, &woken));

    // Without IPC0 IRQ0 pending, bounded loop exits with woken == 0 and restores HOCO & PMSAR0.
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_dualcore_park_m85(3, &woken));
    try std.testing.expectEqual(@as(u32, 0), woken);
    var hoco_stopped: bool = true;
    try std.testing.expectEqual(fw_err.ok, hal.direct.ra8_lpm_get_clock_stop(@as(u8, 1), &hoco_stopped));
    try std.testing.expect(!hoco_stopped);
    try std.testing.expectEqual(@as(u16, 0), @as(*const volatile u16, @ptrFromInt(t_pmsar0_addr)).* & 0x0300);

    // Latch IPC0 channel 0 IRQ0 and dispatch so s_ipc0_wake_flag triggers immediate exit.
    @as(*volatile u32, @ptrFromInt(t_ipc0_sta0_addr)).* = 0x00000001;
    hal.direct.ra8_ipc_dispatch(0);
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_dualcore_park_m85(4, &woken));
    try std.testing.expectEqual(@as(u32, 1), woken);
    try std.testing.expectEqual(@as(u16, 0), @as(*const volatile u16, @ptrFromInt(t_pmsar0_addr)).* & 0x0300);

    // Second park after consumed wake must see woken == 0 again.
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_dualcore_park_m85(2, &woken));
    try std.testing.expectEqual(@as(u32, 0), woken);
}

test "ra8_nsc_dualcore: notify_cpu1" {
    armCpu1ReleaseOk();
    seedValidCpu1Vectors();
    try std.testing.expectEqual(
        fw_err.ok,
        ra8_nsc.ra8_nsc_dualcore_start_m33(t_cpu1_mram_base, t_cpu1_stack_top),
    );

    @as(*volatile u32, @ptrFromInt(t_ipc1_iset0_addr)).* = 0;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_dualcore_notify_cpu1());
    try std.testing.expectEqual(@as(u32, 1), @as(*const volatile u32, @ptrFromInt(t_ipc1_iset0_addr)).* & 1);
}
