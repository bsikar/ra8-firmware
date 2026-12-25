//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tier-2 White-Box Fault Injection & Forensic Bundle Suite
//! (`zig build test-eil-faults`, RA8FW-1938):
//! - Single-checkpoint CoW fan-out over I2C (`nack_every`, `bus_low`, `stretch_ns`),
//!   SPI (`garbage`, `disconnected`), and UART (`stuck`)
//! - Mid-write SD card power-cut/unplug with CoW block-device rollback verifying
//!   FAT32 boot sector & BPB integrity (zero silent corruption)
//! - Deterministic `.ra8bundle` forensic capsule export on a synthetic injected failure

const std = @import("std");
const eil = @import("eil_kit");
const ra8 = @import("ra8");

test "CoW checkpoint fan-out sweeps I2C, SPI, and UART fault modes cleanly" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    const elf_bytes = try eil.buildThumbElf(alloc, .{
        .insns = &.{
            0xBF00, // nop
            0xE7FD, // b -6
        },
    });
    defer alloc.free(elf_bytes);

    var fx = try eil.Fixture.open(alloc, io, .{ .elf_bytes = elf_bytes });
    defer fx.deinit();

    // Attach a real MAX17048 fuel gauge on RIIC so I2C fault modes wrap a live device.
    var gauge = ra8.components.max17048.Gauge{};
    try fx.board().wire.controller.devices.attach(gauge.device());

    // Advance once to checkpoint and capture a single CoW GuestSnapshot.
    _ = try fx.runUntilEvent(.instruction_budget, 100, 0);
    const snap = try fx.captureCowCheckpoint();
    defer fx.destroyCowCheckpoint(snap);

    const i2c_ep: ra8.components.endpoint.Endpoint = .{
        .i2c = .{ .line = .riic, .address = ra8.components.max17048.address },
    };
    const spi_ep: ra8.components.endpoint.Endpoint = .{
        .spi = .{ .channel = 0, .select = 0 },
    };
    const uart_ep: ra8.components.endpoint.Endpoint = .{
        .uart = .{ .channel = 0 },
    };

    const FaultCase = struct {
        ep: ra8.components.endpoint.Endpoint,
        mode: ra8.components.fault.spec.Mode,
    };
    const matrix = [_]FaultCase{
        .{ .ep = i2c_ep, .mode = .{ .nack_every = 2 } },
        .{ .ep = i2c_ep, .mode = .bus_low },
        .{ .ep = i2c_ep, .mode = .{ .stretch_ns = 1_000 } },
        .{ .ep = spi_ep, .mode = .{ .garbage = 0x1337 } },
        .{ .ep = spi_ep, .mode = .disconnected },
        .{ .ep = uart_ep, .mode = .{ .stuck = 0xFF } },
    };

    for (matrix) |fc| {
        _ = try fx.restoreCowCheckpoint(snap);
        try fx.setFault(fc.ep, fc.mode);

        // Verify I2C bus_low actually holds the line low while armed.
        if (fc.mode == .bus_low) {
            try std.testing.expect(fx.board().wire.controller.devices.held_low);
        }

        const res = try fx.runUntilEvent(.instruction_budget, 150, 0);
        try std.testing.expect(res.matched);
        try std.testing.expect(!res.cpu_fault);

        // Clearing fault restores normal bus behavior.
        try fx.clearFault(fc.ep);
    }

    // Final restore verifies gauge answers cleanly after full fault matrix sweep.
    _ = try fx.restoreCowCheckpoint(snap);
    try std.testing.expect(fx.board().wire.controller.devices.answering(ra8.components.max17048.address) != null);
    try fx.expectZeroUnexpectedFaults(.{});
}

test "mid-write SD card power-cut/unplug rolls back cleanly via CoW block journal" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    const elf_bytes = try eil.buildThumbElf(alloc, .{
        .insns = &.{ 0xBF00, 0xE7FE },
    });
    defer alloc.free(elf_bytes);

    var fx = try eil.Fixture.open(alloc, io, .{
        .elf_bytes = elf_bytes,
        .sd_fat32_mib = 34, // valid FAT32 minimum size
    });
    defer fx.deinit();

    // Verify clean FAT32 boot sector signature (0x55 0xAA at bytes 510..511) before checkpoint.
    var clean_mbr: [512]u8 = undefined;
    try std.testing.expect(fx.board().sd.img.read(0, &clean_mbr));
    try std.testing.expectEqual(@as(u8, 0x55), clean_mbr[510]);
    try std.testing.expectEqual(@as(u8, 0xAA), clean_mbr[511]);

    const snap = try fx.captureCowCheckpoint();
    defer fx.destroyCowCheckpoint(snap);

    // Simulate a torn/corrupted block write followed by abrupt SD card power-cut/unplug.
    var torn_block: [512]u8 = @splat(0xEE);
    try std.testing.expect(fx.board().sd.img.write(0, &torn_block));
    var dirty_mbr: [512]u8 = undefined;
    try std.testing.expect(fx.board().sd.img.read(0, &dirty_mbr));
    try std.testing.expectEqual(@as(u8, 0xEE), dirty_mbr[510]);

    fx.unplugSd();
    try std.testing.expectEqual(@as(usize, 0), fx.board().sd.img.held());
    try std.testing.expect(fx.board().sd.img.read(0, &dirty_mbr));
    try std.testing.expectEqual(@as(u8, 0), dirty_mbr[510]);

    // CoW restore must bring back the pre-cut FAT32 image with zero silent corruption.
    _ = try fx.restoreCowCheckpoint(snap);
    var restored_mbr: [512]u8 = undefined;
    try std.testing.expect(fx.board().sd.img.read(0, &restored_mbr));
    try std.testing.expectEqualSlices(u8, &clean_mbr, &restored_mbr);
}

test "synthetic injected failure exports deterministic bounded .ra8bundle capsule" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    // Synthetic failing firmware executing `udf #0` (architectural UsageFault/HardFault).
    const elf_bytes = try eil.buildThumbElf(alloc, .{
        .insns = &.{
            0xBF00, // nop
            0xDE00, // udf #0
            0xE7FE, // b .
        },
        .hardfault_offset = 0x44,
    });
    defer alloc.free(elf_bytes);

    var fx = try eil.Fixture.open(alloc, io, .{
        .elf_bytes = elf_bytes,
        .elf_path = "synthetic_fault_probe.elf",
        .history_frames = 32,
        .checkpoint_every = 8,
    });
    defer fx.deinit();

    _ = try fx.runUntilEvent(.instruction_budget, 100, 0);
    const truth = fx.hardwareTruth();
    try std.testing.expect((truth.crash.cfsr & (1 << 16)) != 0); // CFSR.UNDEFINSTR
    try std.testing.expect((truth.crash.hfsr & (1 << 30)) != 0); // HFSR.FORCED

    const bundle1 = try fx.exportForensicBundle();
    defer alloc.free(bundle1);
    const bundle2 = try fx.exportForensicBundle();
    defer alloc.free(bundle2);

    try std.testing.expect(bundle1.len > 64);
    try std.testing.expect(bundle1.len <= eil.max_forensic_bundle_bytes);
    try std.testing.expectEqualSlices(u8, bundle1, bundle2);
}
