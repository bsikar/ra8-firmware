//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tier-2 White-Box Security Suite (`zig build test-eil-security`, RA8FW-1938):
//! - TrustZone S+NS (`attribution = true`) clean execution & SAU refusal tracking
//! - Hardware-truth refusal counter fidelity (MPU, SAU, POEG, ECC, WDT/IWDT)
//! - MRAM anti-rollback monotonic counter persistence across simulated cold reset

const std = @import("std");
const eil = @import("eil_kit");

test "TrustZone attribution mode boots cleanly and tracks exact SAU refusal counts" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    const elf_bytes = try eil.buildThumbElf(alloc, .{
        .insns = &.{
            0xBF00, // nop
            0xBF00, // nop
            0xE7FE, // b .
        },
    });
    defer alloc.free(elf_bytes);

    var fx = try eil.Fixture.open(alloc, io, .{
        .elf_bytes = elf_bytes,
        .attribution = true,
        .bus_errors = true,
    });
    defer fx.deinit();

    const res = try fx.runUntilEvent(.instruction_budget, 200, 0);
    try std.testing.expect(res.matched);
    try fx.expectZeroUnexpectedFaults(.{});

    // Simulate a forged Non-Secure Callable (NSC) / SAU partition refusal latch
    // and assert hardwareTruth() + expectZeroUnexpectedFaults surface exact count.
    fx.board().partitions.refused += 1;
    const truth = fx.hardwareTruth();
    try std.testing.expectEqual(@as(u64, 1), truth.counters.sau_secure_faults);
    try std.testing.expectError(error.UnexpectedSauFault, fx.expectZeroUnexpectedFaults(.{}));
    try fx.expectZeroUnexpectedFaults(.{ .sau_secure_faults = true });
}

test "hardwareTruth surfaces exact MPU, POEG, ECC, and WDT refusal counts" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    const elf_bytes = try eil.buildThumbElf(alloc, .{
        .insns = &.{ 0xBF00, 0xE7FE },
    });
    defer alloc.free(elf_bytes);

    var fx = try eil.Fixture.open(alloc, io, .{ .elf_bytes = elf_bytes });
    defer fx.deinit();

    try fx.expectZeroUnexpectedFaults(.{});

    // Trigger POEG shutoff assertion, SRAM 1-bit & 2-bit ECC status bits, and WDT/IWDT underflows.
    fx.board().shutoff.groups[0].asserts += 2;
    fx.board().ecc.esr = (1 << 0) | (1 << 3); // bank 0 1-bit + bank 1 2-bit
    fx.board().watchdog.underflows += 1;
    fx.board().heartbeat.underflows += 3;

    const c = fx.hardwareTruth().counters;
    try std.testing.expectEqual(@as(u64, 2), c.poeg_trips);
    try std.testing.expectEqual(@as(u64, 1), c.ecc_single_bit);
    try std.testing.expectEqual(@as(u64, 1), c.ecc_double_bit);
    try std.testing.expectEqual(@as(u64, 1), c.wdt_underflows);
    try std.testing.expectEqual(@as(u64, 3), c.iwdt_underflows);

    try std.testing.expectError(error.UnexpectedEccSingleBit, fx.expectZeroUnexpectedFaults(.{}));
    try fx.expectZeroUnexpectedFaults(.{
        .poeg_trips = true,
        .ecc_single_bit = true,
        .ecc_double_bit = true,
        .wdt_underflows = true,
        .iwdt_underflows = true,
    });
}

test "MRAM anti-rollback security counter rejects downgrade across simulated reboot" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    // Simulate a monotonic security version stored in SRAM/NV slot and validated
    // by a Thumb-16 boot gate:
    //   r0 = counter_addr, r1 = candidate_version, r2 = result_addr
    //   ldr r3, [r0, #0]    (0x6803)  // load committed NV counter
    //   cmp r1, r3          (0x4299)  // candidate < committed ?
    //   blo reject          (0xD303)  // branch +6 bytes -> offset 10 (0x0A)
    //   str r1, [r0, #0]    (0x6001)  // accept: update committed counter
    //   movs r4, #1         (0x2401)  // result = 1 (ACCEPTED)
    //   b done              (0xE000)  // skip reject
    // reject:
    //   movs r4, #0         (0x2400)  // result = 0 (ROLLBACK_REJECTED)
    // done:
    //   str r4, [r2, #0]    (0x6014)
    //   bkpt #0             (0xBE00)
    const counter_addr: u32 = 0x2200_3000;
    const result_addr: u32 = 0x2200_3004;

    const elf_bytes = try eil.buildThumbElf(alloc, .{
        .insns = &.{
            0x6803, // ldr r3, [r0, #0]
            0x4299, // cmp r1, r3
            0xD302, // blo +4 -> skips str + movs + b (3 halfwords = 6B? wait: PC+4+2*imm -> imm=2 => +8B -> index 6)
            0x6001, // str r1, [r0, #0]
            0x2401, // movs r4, #1
            0xE000, // b +0 -> index 7
            0x2400, // movs r4, #0 (index 6)
            0x6014, // str r4, [r2, #0] (index 7)
            0xBE00, // bkpt #0 (index 8)
            0xE7FE, // b .
        },
    });
    defer alloc.free(elf_bytes);

    // Boot 1: upgrade security counter from 0 -> 7.
    var fx1 = try eil.Fixture.open(alloc, io, .{ .elf_bytes = elf_bytes });
    defer fx1.deinit();
    try fx1.writeU32(counter_addr, 0);
    fx1.harness.state.cpu.regs.set(0, counter_addr);
    fx1.harness.state.cpu.regs.set(1, 7);
    fx1.harness.state.cpu.regs.set(2, result_addr);
    const r1 = try fx1.runUntilEvent(.bkpt, 200, 0);
    try std.testing.expect(r1.matched);
    try std.testing.expectEqual(@as(u32, 1), try fx1.readU32(result_addr));
    const persisted_version = try fx1.readU32(counter_addr);
    try std.testing.expectEqual(@as(u32, 7), persisted_version);

    // Boot 2 (simulated cold reset carrying persisted NV counter): attempt rollback 7 -> 5.
    var fx2 = try eil.Fixture.open(alloc, io, .{ .elf_bytes = elf_bytes });
    defer fx2.deinit();
    try fx2.writeU32(counter_addr, persisted_version);
    fx2.harness.state.cpu.regs.set(0, counter_addr);
    fx2.harness.state.cpu.regs.set(1, 5);
    fx2.harness.state.cpu.regs.set(2, result_addr);
    const r2 = try fx2.runUntilEvent(.bkpt, 200, 0);
    try std.testing.expect(r2.matched);
    try std.testing.expectEqual(@as(u32, 0), try fx2.readU32(result_addr));
    try std.testing.expectEqual(@as(u32, 7), try fx2.readU32(counter_addr));
    try fx2.expectZeroUnexpectedFaults(.{ .bkpt_hits = true });
}
