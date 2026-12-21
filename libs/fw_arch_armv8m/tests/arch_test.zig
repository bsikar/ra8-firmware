//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the Armv8-M `arch/arch.h` MUST contract implementation:
//! NVIC bit/offset/priority math, portable SCB fault classification, barriers,
//! IRQ lock/unlock nesting, and 32-bit atomics.

const std = @import("std");
const testing = std.testing;

const arch_abi = @import("arch_unit");
const classify = @import("fault_classify");
const nvic = @import("nvic");
const scb = @import("fault_scb");

test "NVIC bank addresses match Arm v8-M SCS map" {
    try testing.expectEqual(@as(usize, 0xE000_E100), nvic.addr.iser_base);
    try testing.expectEqual(@as(usize, 0xE000_E180), nvic.addr.icer_base);
    try testing.expectEqual(@as(usize, 0xE000_E200), nvic.addr.ispr_base);
    try testing.expectEqual(@as(usize, 0xE000_E300), nvic.addr.iabr_base);
    try testing.expectEqual(@as(usize, 0xE000_E400), nvic.addr.ipr_base);
}

test "NVIC word offset and bit mask address exact register slot" {
    try testing.expectEqual(@as(usize, 0), nvic.wordOffset(0));
    try testing.expectEqual(@as(u32, 1), nvic.bitMask(0));
    try testing.expectEqual(@as(usize, 0), nvic.wordOffset(31));
    try testing.expectEqual(@as(u32, 1 << 31), nvic.bitMask(31));
    try testing.expectEqual(@as(usize, 4), nvic.wordOffset(32));
    try testing.expectEqual(@as(u32, 1), nvic.bitMask(32));
    try testing.expectEqual(@as(usize, 12), nvic.wordOffset(97));
    try testing.expectEqual(@as(u32, 2), nvic.bitMask(97));
}

test "NVIC priority encoding clamps to 8 bits and masks unimplemented low bits" {
    try testing.expectEqual(@as(u8, 0x00), nvic.encodePriority(0));
    try testing.expectEqual(@as(u8, 0x00), nvic.encodePriority(0x0F));
    try testing.expectEqual(@as(u8, 0x10), nvic.encodePriority(0x1F));
    try testing.expectEqual(@as(u8, 0xF0), nvic.encodePriority(255));
    try testing.expectEqual(@as(u8, 0xF0), nvic.encodePriority(999));
}

test "arch_irq_priority_bits matches cortex-m85 and cortex-m33 caps" {
    try testing.expectEqual(@as(u8, 4), arch_abi.arch_irq_priority_bits());
}

test "fault classifier maps SCB status registers to portable kinds" {
    const empty = std.mem.zeroes(scb.FaultStatus);
    const unknown = classify.fromScb(empty, 0x0800_0100);
    try testing.expectEqual(classify.Kind.unknown, unknown.kind);
    try testing.expect(!unknown.address_valid);
    try testing.expectEqual(@as(u32, 0x0800_0100), unknown.pc);
    try testing.expectEqual(@as(u8, 8), unknown.raw_count);

    var mem = empty;
    mem.cfsr = (1 << 1) | (1 << 7); // DACCVIOL + MMARVALID
    mem.mmfar = 0x2200_1234;
    const mem_info = classify.fromScb(mem, 0x1000);
    try testing.expectEqual(classify.Kind.memory, mem_info.kind);
    try testing.expect(mem_info.address_valid);
    try testing.expectEqual(@as(u32, 0x2200_1234), mem_info.address);

    var bus = empty;
    bus.cfsr = (1 << 9) | (1 << 15); // PRECISERR + BFARVALID
    bus.bfar = 0x4008_0000;
    const bus_info = classify.fromScb(bus, 0x2000);
    try testing.expectEqual(classify.Kind.bus, bus_info.kind);
    try testing.expect(bus_info.address_valid);
    try testing.expectEqual(@as(u32, 0x4008_0000), bus_info.address);

    var usage = empty;
    usage.cfsr = 1 << 25; // DIVBYZERO
    const usage_info = classify.fromScb(usage, 0x3000);
    try testing.expectEqual(classify.Kind.usage, usage_info.kind);
    try testing.expect(!usage_info.address_valid);

    var sec = empty;
    sec.sfsr = (1 << 1) | (1 << 6); // INVIS + SFARVALID
    sec.sfar = 0x0200_0000;
    const sec_info = classify.fromScb(sec, 0x4000);
    try testing.expectEqual(classify.Kind.secure, sec_info.kind);
    try testing.expect(sec_info.address_valid);
    try testing.expectEqual(@as(u32, 0x0200_0000), sec_info.address);

    var dbg = empty;
    dbg.dfsr = 1 << 1;
    try testing.expectEqual(classify.Kind.debug, classify.fromScb(dbg, 0).kind);

    var hard = empty;
    hard.hfsr = 1 << 30;
    try testing.expectEqual(classify.Kind.hard, classify.fromScb(hard, 0).kind);
}

test "irq lock and unlock nest on host" {
    const outer = arch_abi.arch_irq_lock();
    const inner = arch_abi.arch_irq_lock();
    try testing.expectEqual(@as(u32, 1), inner);
    arch_abi.arch_irq_unlock(inner);
    arch_abi.arch_irq_unlock(outer);
}

test "arch_irq_* NVIC operations are host-safe and bounds-checked" {
    arch_abi.arch_irq_enable(5);
    arch_abi.arch_irq_set_priority(5, 0x30);
    arch_abi.arch_irq_set_pending(5);
    try testing.expect(!arch_abi.arch_irq_is_active(5));
    arch_abi.arch_irq_disable(5);

    // Out-of-range IRQ numbers must be ignored without faulting.
    arch_abi.arch_irq_enable(nvic.limits.max_irq);
    arch_abi.arch_irq_disable(nvic.limits.max_irq + 1);
    arch_abi.arch_irq_set_priority(nvic.limits.max_irq, 0x10);
    arch_abi.arch_irq_set_pending(nvic.limits.max_irq);
    try testing.expect(!arch_abi.arch_irq_is_active(nvic.limits.max_irq));
}

test "barriers and atomics operate cleanly on host" {
    arch_abi.arch_barrier_data_sync();
    arch_abi.arch_barrier_mem();
    arch_abi.arch_barrier_inst_sync();

    var word: u32 = 10;
    try testing.expectEqual(@as(u32, 10), arch_abi.arch_atomic_load(&word));
    arch_abi.arch_atomic_store(&word, 25);
    try testing.expectEqual(@as(u32, 25), arch_abi.arch_atomic_load(&word));
    try testing.expectEqual(@as(u32, 25), arch_abi.arch_atomic_add(&word, 5));
    try testing.expectEqual(@as(u32, 30), arch_abi.arch_atomic_load(&word));
    try testing.expect(!arch_abi.arch_atomic_cas(&word, 99, 40));
    try testing.expect(arch_abi.arch_atomic_cas(&word, 30, 42));
    try testing.expectEqual(@as(u32, 42), arch_abi.arch_atomic_load(&word));
    try testing.expect(!arch_abi.arch_atomic_cas(null, 0, 1));
    try testing.expectEqual(@as(u32, 0), arch_abi.arch_atomic_add(null, 1));
    try testing.expectEqual(@as(u32, 0), arch_abi.arch_atomic_load(null));
    arch_abi.arch_atomic_store(null, 1);
}
