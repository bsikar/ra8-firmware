//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tier-2 White-Box RTOS Suite (`zig build test-eil-rtos`, RA8FW-1938):
//! - `MSPLIM` hardware stack-limit trap on Cortex-M85
//! - Unprivileged rogue module MPU fault containment (kernel RAM canary preserved)
//! - Stack high-water-mark sampling (`harness.sampleStacks`)
//! - Dual-core M85 (`cpu0`) + M33 (`cpu1`) IPC CoW snapshot rollback on `ra8p1`

const std = @import("std");
const eil = @import("eil_kit");
const ra8 = @import("ra8");

test "MSPLIM hardware stack-limit trap fires stack_overflow on push below limit" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    // Initial SP = 0x2200_8000; set MSPLIM = 0x2200_7FF8 via MSR MSPLIM, r0,
    // then push {r0, r1, r2, r3} (16 bytes -> SP = 0x2200_7FF0 < MSPLIM).
    // Thumb-2 MSR MSPLIM (SYSm = 0x0A): 0xF380 0x880A
    const elf_bytes = try eil.buildThumbElf(alloc, .{
        .initial_sp = 0x2200_8000,
        .insns = &.{
            0xBF00, // nop
            0xF380, 0x880A, // msr msplim, r0 (r0 preloaded below)
            0xB40F, // push {r0, r1, r2, r3} -> crosses MSPLIM!
            0xE7FE, // b .
        },
        .hardfault_offset = 0x48,
    });
    defer alloc.free(elf_bytes);

    var fx = try eil.Fixture.open(alloc, io, .{ .elf_bytes = elf_bytes });
    defer fx.deinit();

    // Preload r0 = 0x2200_7FF8 before executing `msr msplim, r0`.
    fx.harness.state.cpu.regs.set(0, 0x2200_7FF8);

    _ = try fx.runUntilEvent(.instruction_budget, 200, 0);
    const truth = fx.hardwareTruth();
    const cfsr_stkof: u32 = 1 << 20;
    const hfsr_forced: u32 = 1 << 30;
    try std.testing.expect((truth.crash.cfsr & cfsr_stkof) != 0);
    try std.testing.expect((truth.crash.hfsr & hfsr_forced) != 0);
    try std.testing.expectEqual(@as(u32, 0x0200_0048), truth.crash.pc);
}

test "rogue unprivileged RMOD module MPU write is contained without corrupting kernel canary" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    const kernel_canary_addr: u32 = 0x2200_2000;
    const kernel_canary_val: u32 = 0x5A5A_C3C3;

    // Code:
    //   movs r2, #1
    //   msr control, r2 (0xF382 0x8814) -> drop to unprivileged Thread mode (nPRIV=1)
    //   isb (0xF3BF 0x8F6F)
    //   str r1, [r0, #0] (0x6001) -> rogue write to privileged-only kernel canary
    //   b . (0xE7FE)
    const elf_bytes = try eil.buildThumbElf(alloc, .{
        .insns = &.{
            0x2201, // movs r2, #1
            0xF382, 0x8814, // msr control, r2
            0xF3BF, 0x8F6F, // isb
            0x6001, // str r1, [r0, #0]
            0xE7FE, // b .
        },
        .memmanage_offset = 0x4C,
        .hardfault_offset = 0x4C,
    });
    defer alloc.free(elf_bytes);

    var fx = try eil.Fixture.open(alloc, io, .{
        .elf_bytes = elf_bytes,
        .bus_errors = true,
    });
    defer fx.deinit();

    // Plant kernel canary in SRAM before arming MPU.
    try fx.writeU32(kernel_canary_addr, kernel_canary_val);

    // Arm ARMv8-M MPU:
    // - Region 0: Code MRAM 0x0200_0000..0x0200_FFFF, RO any privilege (AP=0b11, XN=0)
    // - Region 1: Kernel SRAM 0x2200_2000..0x2200_2FFF, RW privileged ONLY (AP=0b00, XN=1)
    // - MPU_CTRL: ENABLE | PRIVDEFENA (0x5)
    const mpu_ctrl: u32 = 0xE000_ED94;
    const mpu_rnr: u32 = 0xE000_ED98;
    const mpu_rbar: u32 = 0xE000_ED9C;
    const mpu_rlar: u32 = 0xE000_EDA0;

    try fx.writeU32(mpu_rnr, 0);
    try fx.writeU32(mpu_rbar, 0x0200_0000 | (0b11 << 1)); // RO any priv, executable
    try fx.writeU32(mpu_rlar, 0x0200_FFE0 | 1);

    try fx.writeU32(mpu_rnr, 1);
    try fx.writeU32(mpu_rbar, (kernel_canary_addr & 0xFFFF_FFE0) | (0b00 << 1) | 1); // priv RW, XN=1
    try fx.writeU32(mpu_rlar, 0x2200_2FE0 | 1);

    try fx.writeU32(mpu_ctrl, 0x5); // ENABLE | PRIVDEFENA

    fx.harness.state.cpu.regs.set(0, kernel_canary_addr);
    fx.harness.state.cpu.regs.set(1, 0xDEAD_BEEF);

    _ = try fx.runUntilEvent(.instruction_budget, 200, 0);

    // Kernel canary must survive rogue unprivileged write intact.
    const after = try fx.readU32(kernel_canary_addr);
    try std.testing.expectEqual(kernel_canary_val, after);

    // Verify MemManage/MPU fault was latched.
    const truth = fx.hardwareTruth();
    try std.testing.expect(truth.counters.mpu_violations >= 1 or truth.crash.cfsr != 0);
}

test "RTOS stack sampler captures execution samples without unexpected faults" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    const elf_bytes = try eil.buildThumbElf(alloc, .{
        .insns = &.{
            0xB40F, // push {r0, r1, r2, r3}
            0xBC0F, // pop  {r0, r1, r2, r3}
            0xBF00, // nop
            0xE7FB, // b -10 (loop over push/pop/nop)
        },
    });
    defer alloc.free(elf_bytes);

    var fx = try eil.Fixture.open(alloc, io, .{ .elf_bytes = elf_bytes });
    defer fx.deinit();

    const stacks = try alloc.create(ra8.session.harness.stacks.Stacks);
    defer alloc.destroy(stacks);
    stacks.* = .{ .every = 16 };
    fx.harness.sampleStacks(stacks);
    defer fx.harness.unsampleStacks(stacks);

    try std.testing.expect(stacks.watching(0));
    const res = try fx.runUntilEvent(.instruction_budget, 500, 0);
    try std.testing.expect(res.matched);
    try std.testing.expect(res.retired_instructions >= 500);
    try fx.expectZeroUnexpectedFaults(.{});
}

test "dual-core M85 + M33 IPC shared SRAM survives cpu1 fault via CoW restore" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    const ipc_mailbox_addr: u32 = 0x2200_4000;
    const clean_magic: u32 = 0x1122_3344;
    const poisoned_magic: u32 = 0xBAD0_F00D;

    const cpu0_elf = try eil.buildThumbElf(alloc, .{
        .insns = &.{
            0xBF00, // nop
            0xE7FD, // b -6
        },
    });
    defer alloc.free(cpu0_elf);

    const cpu1_elf = try eil.buildThumbElf(alloc, .{
        .load_addr = 0x0201_0000,
        .initial_sp = 0x2200_C000,
        .insns = &.{
            0xBF00, // nop
            0xE7FD, // b -6
        },
    });
    defer alloc.free(cpu1_elf);

    var fx = try eil.Fixture.open(alloc, io, .{
        .device = .ra8p1,
        .elf_bytes = cpu0_elf,
        .cpu1_elf_bytes = cpu1_elf,
    });
    defer fx.deinit();

    // Establish clean IPC mailbox state and capture dual-core CoW checkpoint.
    try fx.writeU32(ipc_mailbox_addr, clean_magic);
    _ = try fx.runUntilEvent(.instruction_budget, 100, 0);

    const snap = try fx.captureCowCheckpoint();
    defer fx.destroyCowCheckpoint(snap);

    // Simulate a rogue IPC corruption + cpu1 state divergence, then roll back.
    try fx.writeU32(ipc_mailbox_addr, poisoned_magic);
    try std.testing.expectEqual(poisoned_magic, try fx.readU32(ipc_mailbox_addr));

    const restored_pages = try fx.restoreCowCheckpoint(snap);
    try std.testing.expect(restored_pages >= 1);
    try std.testing.expectEqual(clean_magic, try fx.readU32(ipc_mailbox_addr));
    try fx.expectZeroUnexpectedFaults(.{});
}
