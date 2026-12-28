//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the NVIC + ICU IELSR allocator (ra8_isr).

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");

const isr_handler_marker: i32 = 0xBEEF;
const isr_slot_out_of_range: u16 = 500;
const isr_slot_poison: u16 = 0xFFFF;
const isr_event_base: u16 = 0x50;
const isr_test_priority: u8 = 5;

var call_count: i32 = 0;
var last_ctx_val: i32 = 0;
var ctx_scratch: u32 = 0;

fn resetCounts() void {
    call_count = 0;
    last_ctx_val = 0;
    ctx_scratch = 0;
}

fn stubHandlerA(ctx: ?*anyopaque) callconv(.c) void {
    call_count += 1;
    if (ctx) |ptr| {
        const val_ptr: *const i32 = @ptrCast(@alignCast(ptr));
        last_ctx_val = val_ptr.*;
    }
}

fn stubHandlerB(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
    call_count += 1;
}

test "ra8_isr_init clears slots" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());

    var slot: u16 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_lookup_slot(42, &slot));
    try std.testing.expectEqual(@as(u16, ht.ra8_isr_slot_none), slot);
}

test "ra8_isr_register: first registration gets slot 0" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());

    var slot: u16 = isr_slot_poison;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_register(0x50, stubHandlerA, null, 5, &slot));
    try std.testing.expectEqual(@as(u16, 0), slot);

    var slot2: u16 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_lookup_slot(0x50, &slot2));
    try std.testing.expectEqual(@as(u16, 0), slot2);

    const ielsr = soc.icu.ra8_icu_ielsr(0);
    try std.testing.expect(ielsr != null);
    try std.testing.expectEqual(@as(u32, 0x50), ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_iels_mask));
}

test "ra8_isr_register: NULL handler rejected" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_isr_register(1, null, null, 0, null));
}

test "ra8_isr_register: priority out of range" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_isr_register(1, stubHandlerA, null, 99, null));
}

test "ra8_isr_register: duplicate event rejected" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_register(7, stubHandlerA, null, 0, null));
    try std.testing.expectEqual(fw_core.err.exists, hal.abi.ra8_isr_register(7, stubHandlerA, null, 0, null));
}

test "ra8_isr_unregister frees the slot" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_register(9, stubHandlerA, null, 0, null));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_unregister(9));
    try std.testing.expectEqual(fw_core.err.not_found, hal.abi.ra8_isr_unregister(9));
}

test "ra8_isr_dispatch invokes the registered handler" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());
    resetCounts();

    var marker: i32 = isr_handler_marker;
    var slot: u16 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_register(11, stubHandlerA, &marker, 0, &slot));
    hal.abi.ra8_isr_dispatch(slot);
    try std.testing.expectEqual(@as(i32, 1), call_count);
    try std.testing.expectEqual(@as(i32, 0xBEEF), last_ctx_val);
}

test "ra8_isr_dispatch out-of-range is a no-op" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());
    resetCounts();

    hal.abi.ra8_isr_dispatch(isr_slot_out_of_range);
    try std.testing.expectEqual(@as(i32, 0), call_count);
}

test "ra8_isr_register: distinct events -> distinct slots" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());

    var slot_a: u16 = 0;
    var slot_b: u16 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_register(0x30, stubHandlerA, &ctx_scratch, 1, &slot_a));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_register(0x31, stubHandlerB, null, 2, &slot_b));
    try std.testing.expect(slot_a != slot_b);
}

test "ra8_isr_set_priority: updates stored priority" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_register(0x20, stubHandlerA, null, 0, null));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_set_priority(0x20, 3));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_isr_set_priority(0x20, 99));
    try std.testing.expectEqual(fw_core.err.not_found, hal.abi.ra8_isr_set_priority(0xFF, 3));
}

test "ra8_isr_lookup_slot: NULL out rejected" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_isr_lookup_slot(1, null));
}

test "internal_find_event MC/DC: in_use && event==query" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());

    var slot_v1: u16 = isr_slot_poison;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_lookup_slot(0x40, &slot_v1));
    try std.testing.expectEqual(@as(u16, ht.ra8_isr_slot_none), slot_v1);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_register(0x40, stubHandlerA, null, 0, null));

    var slot_v2: u16 = isr_slot_poison;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_lookup_slot(0x41, &slot_v2));
    try std.testing.expectEqual(@as(u16, ht.ra8_isr_slot_none), slot_v2);

    var slot_v3: u16 = isr_slot_poison;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_lookup_slot(0x40, &slot_v3));
    try std.testing.expectEqual(@as(u16, 0), slot_v3);
}

test "ra8_isr_set_dtc: arm sets DTCE, disarm clears it, IELS kept" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());

    var slot: u16 = isr_slot_poison;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_register(0xCC, stubHandlerA, null, 4, &slot));
    try std.testing.expect(slot != isr_slot_poison);

    const ielsr = soc.icu.ra8_icu_ielsr(slot);
    try std.testing.expect(ielsr != null);
    try std.testing.expectEqual(@as(u32, 0xCC), ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_iels_mask));
    try std.testing.expectEqual(@as(u32, 0), ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_dtce_mask));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_set_dtc(slot, true));
    try std.testing.expect((ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_dtce_mask)) != 0);
    try std.testing.expectEqual(@as(u32, 0xCC), ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_iels_mask));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_set_dtc(slot, false));
    try std.testing.expectEqual(@as(u32, 0), ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_dtce_mask));
    try std.testing.expectEqual(@as(u32, 0xCC), ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_iels_mask));
}

test "ra8_isr_set_dtc: IR status flag preserved across arm/disarm" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());

    var slot: u16 = isr_slot_poison;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_register(0x33, stubHandlerA, null, 0, &slot));

    const ielsr = soc.icu.ra8_icu_ielsr(slot);
    try std.testing.expect(ielsr != null);
    ielsr.?.* |= @as(u32, soc.icu.ra8_ielsr_ir_mask);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_set_dtc(slot, true));
    try std.testing.expect((ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_dtce_mask)) != 0);
    try std.testing.expect((ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_ir_mask)) != 0);
    try std.testing.expectEqual(@as(u32, 0x33), ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_iels_mask));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_set_dtc(slot, false));
    try std.testing.expectEqual(@as(u32, 0), ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_dtce_mask));
    try std.testing.expect((ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_ir_mask)) != 0);
    try std.testing.expectEqual(@as(u32, 0x33), ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_iels_mask));
}

test "ra8_isr_set_dtc: rejects out-of-range and unregistered slots" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_isr_set_dtc(isr_slot_out_of_range, true));
    try std.testing.expectEqual(fw_core.err.not_found, hal.abi.ra8_isr_set_dtc(0, true));
    try std.testing.expectEqual(fw_core.err.not_found, hal.abi.ra8_isr_set_dtc(0, false));
}

test "ra8_isr_register: registration past the last slot reports no_mem" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());

    for (0..@intCast(ht.ra8_isr_slot_count)) |i_usize| {
        const i: u16 = @intCast(i_usize);
        const event: soc.elc.Ra8ElcEvent = isr_event_base + i;
        var slot: u16 = isr_slot_poison;
        try std.testing.expectEqual(
            fw_core.err.ok,
            hal.abi.ra8_isr_register(event, stubHandlerB, null, isr_test_priority, &slot),
        );
        try std.testing.expectEqual(i, slot);
    }

    const overflow_event: soc.elc.Ra8ElcEvent = isr_event_base + @as(u16, @intCast(ht.ra8_isr_slot_count));
    var overflow_slot: u16 = isr_slot_poison;
    try std.testing.expectEqual(
        fw_core.err.no_mem,
        hal.abi.ra8_isr_register(overflow_event, stubHandlerB, null, isr_test_priority, &overflow_slot),
    );
    try std.testing.expectEqual(isr_slot_poison, overflow_slot);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_isr_init());
}
