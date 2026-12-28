//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ref-counted MSTP wrapper (ra8_mstp).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const t_module_sweep: u16 = 255;
const t_ref_unset: u8 = 0xFF;
const t_psarb_usb_ns: u32 = 0x00001800;

fn peekBit(id: soc.mstp.Ra8Mstp) bool {
    const reg: usize = @intCast(hal.direct.ra8_mstp_id_reg(id));
    const bit: u5 = @intCast(hal.direct.ra8_mstp_id_bit(id));
    const base: [*]const volatile u32 = @ptrCast(&soc.mstp.ra8_mstp().*.MSTPCRA);
    return (base[reg] & (@as(u32, 1) << bit)) != 0;
}

fn psarbPtr() *volatile u32 {
    return @ptrFromInt(@as(usize, @intCast(ht.ra8_pscu_psarb_addr)));
}

test "ra8_mstp_init -> all stopped, zero refcounts" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());

    const mstp = soc.mstp.ra8_mstp();
    try std.testing.expectEqual(@as(u32, 0xFFFFFFF0), mstp.*.MSTPCRA);
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), mstp.*.MSTPCRB);
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), mstp.*.MSTPCRC);
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), mstp.*.MSTPCRD);
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), mstp.*.MSTPCRE);

    var ref: u8 = t_ref_unset;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_sci0, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_dmac0_dtc0, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);
}

test "ra8_mstp_enable: first request clears bit" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expect(peekBit(soc.mstp.ra8_mstp_sci0));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_sci0));
    try std.testing.expect(!peekBit(soc.mstp.ra8_mstp_sci0));

    var ref: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_sci0, &ref));
    try std.testing.expectEqual(@as(u8, 1), ref);
}

test "ra8_mstp_enable: second request increments refcount only" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_dmac0_dtc0));
    try std.testing.expect(!peekBit(soc.mstp.ra8_mstp_dmac0_dtc0));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_dmac0_dtc0));
    try std.testing.expect(!peekBit(soc.mstp.ra8_mstp_dmac0_dtc0));

    var ref: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_dmac0_dtc0, &ref));
    try std.testing.expectEqual(@as(u8, 2), ref);
}

test "ra8_mstp_disable: bit stays clear until refcount hits 0" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_dmac0_dtc0));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_dmac0_dtc0));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_disable(soc.mstp.ra8_mstp_dmac0_dtc0));
    try std.testing.expect(!peekBit(soc.mstp.ra8_mstp_dmac0_dtc0));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_disable(soc.mstp.ra8_mstp_dmac0_dtc0));
    try std.testing.expect(peekBit(soc.mstp.ra8_mstp_dmac0_dtc0));

    var ref: u8 = t_ref_unset;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_dmac0_dtc0, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);
}

test "ra8_mstp_disable: underflow rejected" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_mstp_disable(soc.mstp.ra8_mstp_sci0));
}

test "ra8_mstp_enable / disable / get_refcount: invalid id" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());

    const bogus: soc.mstp.Ra8Mstp = @as(soc.mstp.Ra8Mstp, (7 << 8) | 0);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_mstp_enable(bogus));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_mstp_disable(bogus));

    var ref: u8 = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_mstp_get_refcount(bogus, &ref));

    const bogus2: soc.mstp.Ra8Mstp = @as(soc.mstp.Ra8Mstp, (0 << 8) | 33);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_mstp_enable(bogus2));
}

test "ra8_mstp_get_refcount: NULL out_ref" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_sci0, null));
}

test "ra8_mstp_is_stopped: tracks live bit" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());

    var stopped: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_is_stopped(soc.mstp.ra8_mstp_iic0, &stopped));
    try std.testing.expect(stopped);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_iic0));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_is_stopped(soc.mstp.ra8_mstp_iic0, &stopped));
    try std.testing.expect(!stopped);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_mstp_is_stopped(soc.mstp.ra8_mstp_iic0, null));
}

test "ra8_mstp_enable: neighbor bits unchanged" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());

    const before: u32 = soc.mstp.ra8_mstp().*.MSTPCRB;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_sci3));

    const after: u32 = soc.mstp.ra8_mstp().*.MSTPCRB;
    const expected: u32 = before & ~(@as(u32, 1) << 28);
    try std.testing.expectEqual(expected, after);
}

test "ra8_mstp_enable: covers MSTPCRA..MSTPCRE" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_sram0));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_sci0));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_crc));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_adc16h));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_gpt0));

    try std.testing.expect(!peekBit(soc.mstp.ra8_mstp_sram0));
    try std.testing.expect(!peekBit(soc.mstp.ra8_mstp_sci0));
    try std.testing.expect(!peekBit(soc.mstp.ra8_mstp_crc));
    try std.testing.expect(!peekBit(soc.mstp.ra8_mstp_adc16h));
    try std.testing.expect(!peekBit(soc.mstp.ra8_mstp_gpt0));
}

test "ra8_mstp_enable: refcount saturation rejected" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());

    for (0..t_module_sweep) |_| {
        try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_dmac0_dtc0));
    }
    var ref: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_dmac0_dtc0, &ref));
    try std.testing.expectEqual(@as(u8, 255), ref);

    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_dmac0_dtc0));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_dmac0_dtc0, &ref));
    try std.testing.expectEqual(@as(u8, 255), ref);
}

test "ra8_mstp_is_stopped: invalid id rejected" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());

    var stopped: bool = false;
    const bogus: soc.mstp.Ra8Mstp = @as(soc.mstp.Ra8Mstp, (9 << 8) | 0);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_mstp_is_stopped(bogus, &stopped));
}

test "ra8_mstp_enable: readback timeout rolls the refcount back" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRB));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_sci0));
    var ref: u8 = t_ref_unset;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_sci0, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&soc.mstp.ra8_mstp().*.MSTPCRB, 2));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_sci0));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_sci0, &ref));
    try std.testing.expectEqual(@as(u8, 1), ref);

    mocks.ra8_fake_mmio_reset();
}

test "ra8_mstp_disable: readback timeout keeps the module owned" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_sci0));

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRB));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_mstp_disable(soc.mstp.ra8_mstp_sci0));
    var ref: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_sci0, &ref));
    try std.testing.expectEqual(@as(u8, 1), ref);

    mocks.ra8_fake_mmio_reset();
}

test "ra8_mstp_init: readback timeout on the last register surfaces" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRE));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_mstp_init());

    mocks.ra8_fake_mmio_reset();
}

test "mstp nsMask: reads PSAR, 0 for MSTPCRA" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(@as(u32, 0), hal.helpers.mstp.nsMask(@intCast(soc.mstp.ra8_mstp_reg_a)));

    psarbPtr().* = t_psarb_usb_ns;
    try std.testing.expectEqual(t_psarb_usb_ns, hal.helpers.mstp.nsMask(@intCast(soc.mstp.ra8_mstp_reg_b)));

    psarbPtr().* = 0;
    try std.testing.expectEqual(@as(u32, 0), hal.helpers.mstp.nsMask(@intCast(soc.mstp.ra8_mstp_reg_b)));
}

test "ra8_mstp_init: succeeds with USB delegated Non-secure" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    psarbPtr().* = t_psarb_usb_ns;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());

    psarbPtr().* = 0;
}
