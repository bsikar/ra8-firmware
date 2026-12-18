// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_flash_journal.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/flash_journal/src/main.c`.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_journal_seq_small: u32 = 42;
const k_byte_mask: u32 = 0xFF;
const k_journal_seq_wide: u32 = 0xDEADBEEF;

const k_test_flash_record_bytes: usize = 16;
const k_test_flash_record_addr: u32 = 0x0;
const k_test_flash_instance: u8 = 0;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    c.ra8_fake_xspi_flash_install();
    _ = c.ra8_xspi_init(k_test_flash_instance, c.k_ra8_xspi_lio_1s1s1s);
}

fn flashJournalPack(counter: u32, rec: []u8) void {
    for (0..4) |i| {
        const shift: u5 = @intCast(8 * i);
        rec[i] = @intCast((counter >> shift) & k_byte_mask);
    }
    var j: usize = 4;
    while (j < k_test_flash_record_bytes) : (j += 1) {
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
    var rec: [k_test_flash_record_bytes]u8 = undefined;
    flashJournalPack(k_journal_seq_wide, &rec);
    try std.testing.expectEqual(@as(u8, 0xEF), rec[0]);
    try std.testing.expectEqual(@as(u8, 0xDE), rec[3]);
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), flashJournalUnpack(&rec));
}

// MC/DC: `erase!=ok || program!=ok || read!=ok`.
test "flash_journal: erase + program + read sequence ok" {
    resetWorld();
    var rec: [k_test_flash_record_bytes]u8 = undefined;
    flashJournalPack(k_journal_seq_small, &rec);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_erase_sector(k_test_flash_instance, k_test_flash_record_addr),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_program(
            k_test_flash_instance,
            k_test_flash_record_addr,
            &rec,
            k_test_flash_record_bytes,
        ),
    );
    var back: [k_test_flash_record_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_read(
            k_test_flash_instance,
            k_test_flash_record_addr,
            &back,
            k_test_flash_record_bytes,
        ),
    );
}

test "flash_journal: program rejects bad instance" {
    resetWorld();
    var rec: [k_test_flash_record_bytes]u8 = @splat(0);
    try std.testing.expect(
        c.ra8_xspi_flash_program(99, 0, &rec, k_test_flash_record_bytes) != c.k_ra8_ok,
    );
}

test "flash_journal: read rejects NULL buf" {
    resetWorld();
    try std.testing.expect(
        c.ra8_xspi_flash_read(k_test_flash_instance, 0, null, k_test_flash_record_bytes) != c.k_ra8_ok,
    );
}
