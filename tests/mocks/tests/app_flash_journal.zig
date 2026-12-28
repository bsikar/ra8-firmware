// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_flash_journal`.
//! Mirrors `examples/ek_ra8d2/flash_journal/src/main`.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");

const journal_seq_small: u32 = 42;
const byte_mask: u32 = 0xFF;
const journal_seq_wide: u32 = 0xDEADBEEF;

const test_flash_record_bytes: usize = 16;
const test_flash_record_addr: u32 = 0x0;
const test_flash_instance: u8 = 0;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    mocks.ra8_fake_xspi_flash_install();
    _ = hal.abi.ra8_xspi_init(test_flash_instance, soc.ospi.ra8_xspi_lio_1s1s1s);
}

fn flashJournalPack(counter: u32, rec: []u8) void {
    for (0..4) |i| {
        const shift: u5 = @intCast(8 * i);
        rec[i] = @intCast((counter >> shift) & byte_mask);
    }
    var j: usize = 4;
    while (j < test_flash_record_bytes) : (j += 1) {
        rec[j] = @intCast(j);
    }
}

fn flashJournalUnpack(rec: []const u8) u32 {
    var v: u32 = 0;
    for (0..4) |i| {
        const shift: u5 = @intCast(8 * i);
        v |= @as(u32, rec[i]) << shift;
    }
    return v;
}

test "flash_journal: pack/unpack round-trip" {
    resetWorld();
    var rec: [test_flash_record_bytes]u8 = undefined;
    flashJournalPack(journal_seq_wide, &rec);
    try std.testing.expectEqual(@as(u8, 0xEF), rec[0]);
    try std.testing.expectEqual(@as(u8, 0xDE), rec[3]);
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), flashJournalUnpack(&rec));
}

// MC/DC: `erase!=ok || program!=ok || read!=ok`.
test "flash_journal: erase + program + read sequence ok" {
    resetWorld();
    var rec: [test_flash_record_bytes]u8 = undefined;
    flashJournalPack(journal_seq_small, &rec);
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_xspi_flash_erase_sector(test_flash_instance, test_flash_record_addr),
    );
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_xspi_flash_program(
            test_flash_instance,
            test_flash_record_addr,
            &rec,
            test_flash_record_bytes,
        ),
    );
    var back: [test_flash_record_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_xspi_flash_read(
            test_flash_instance,
            test_flash_record_addr,
            &back,
            test_flash_record_bytes,
        ),
    );
}

test "flash_journal: program rejects bad instance" {
    resetWorld();
    var rec: [test_flash_record_bytes]u8 = @splat(0);
    try std.testing.expect(
        hal.abi.ra8_xspi_flash_program(99, 0, &rec, test_flash_record_bytes) != err.ok,
    );
}

test "flash_journal: read rejects NULL buf" {
    resetWorld();
    try std.testing.expect(
        hal.abi.ra8_xspi_flash_read(test_flash_instance, 0, null, test_flash_record_bytes) != err.ok,
    );
}
