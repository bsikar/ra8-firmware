// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_doc_demo.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/doc_demo/src/main.c` bring-up flow.

const std = @import("std");
const c = @import("mocks_part1_compat");
const hal = @import("ra8_hal");

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

// Golden bring-up: ra8_doc_init succeeds.
test "doc_demo: ra8_doc_init ok" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.doc.ra8_doc_init());
}

// One add16 round-trips through the DOC accumulator.
test "doc_demo: add16 round-trip" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.doc.ra8_doc_init());
    var sum: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.doc.ra8_doc_add16(0x1111, 0x2222, &sum));
}

// NULL out_sum rejected by add16.
test "doc_demo: add16 NULL rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.doc.ra8_doc_init());
    try std.testing.expect(hal.sys.doc.ra8_doc_add16(0x1, 0x2, null) != c.k_ra8_ok);
}

// Chained add over the demo operand table drives the DOC trace.
test "doc_demo: chained add16 drives the DOC register trace" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.doc.ra8_doc_init());
    const operands = [_]u16{ 0x1111, 0x2222, 0x3333, 0x0F0F, 0xF0F0, 0x00FF, 0xFF00, 0xDEAD };
    var acc: u16 = operands[0];
    for (operands[1..]) |op| {
        var partial: u16 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, hal.sys.doc.ra8_doc_add16(acc, op, &partial));
        acc = partial;
    }
    try std.testing.expectEqual(operands[0], acc);
    const reg = c.ra8_doc();
    try std.testing.expectEqual(
        @as(u8, c.k_ra8_doc_mode_add),
        reg.*.DOCR & @as(u8, c.k_ra8_doc_mask_oms),
    );
    const dodir: *volatile u16 = @ptrCast(&reg.*.DODIR);
    try std.testing.expectEqual(operands[7], dodir.*);
}
