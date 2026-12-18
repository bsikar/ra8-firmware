//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ref-counted MSTP wrapper (ra8_mstp.c).

const std = @import("std");
const c = @import("hal_part2_compat");

const k_t_module_sweep: u16 = 255;
const k_t_ref_unset: u8 = 0xFF;
const k_t_psarb_usb_ns: u32 = 0x00001800;

fn internalPeekBit(id: c.ra8_mstp_t) bool {
    const reg: usize = @intCast(c.ra8_mstp_id_reg(id));
    const bit: u5 = @intCast(c.ra8_mstp_id_bit(id));
    const base: [*]const volatile u32 = @ptrCast(&c.ra8_mstp().*.MSTPCRA);
    return (base[reg] & (@as(u32, 1) << bit)) != 0;
}

fn psarbPtr() *volatile u32 {
    return @ptrFromInt(@as(usize, @intCast(c.k_ra8_pscu_psarb_addr)));
}

test "ra8_mstp_init -> all stopped, zero refcounts" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());

    const mstp = c.ra8_mstp();
    try std.testing.expectEqual(@as(u32, 0xFFFFFFF0), mstp.*.MSTPCRA);
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), mstp.*.MSTPCRB);
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), mstp.*.MSTPCRC);
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), mstp.*.MSTPCRD);
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), mstp.*.MSTPCRE);

    var ref: u8 = k_t_ref_unset;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(c.k_ra8_mstp_sci0, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(c.k_ra8_mstp_dmac0_dtc0, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);
}

test "ra8_mstp_enable: first request clears bit" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expect(internalPeekBit(c.k_ra8_mstp_sci0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_sci0));
    try std.testing.expect(!internalPeekBit(c.k_ra8_mstp_sci0));

    var ref: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(c.k_ra8_mstp_sci0, &ref));
    try std.testing.expectEqual(@as(u8, 1), ref);
}

test "ra8_mstp_enable: second request increments refcount only" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_dmac0_dtc0));
    try std.testing.expect(!internalPeekBit(c.k_ra8_mstp_dmac0_dtc0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_dmac0_dtc0));
    try std.testing.expect(!internalPeekBit(c.k_ra8_mstp_dmac0_dtc0));

    var ref: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(c.k_ra8_mstp_dmac0_dtc0, &ref));
    try std.testing.expectEqual(@as(u8, 2), ref);
}

test "ra8_mstp_disable: bit stays clear until refcount hits 0" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_dmac0_dtc0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_dmac0_dtc0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_disable(c.k_ra8_mstp_dmac0_dtc0));
    try std.testing.expect(!internalPeekBit(c.k_ra8_mstp_dmac0_dtc0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_disable(c.k_ra8_mstp_dmac0_dtc0));
    try std.testing.expect(internalPeekBit(c.k_ra8_mstp_dmac0_dtc0));

    var ref: u8 = k_t_ref_unset;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(c.k_ra8_mstp_dmac0_dtc0, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);
}

test "ra8_mstp_disable: underflow rejected" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_mstp_disable(c.k_ra8_mstp_sci0));
}

test "ra8_mstp_enable / disable / get_refcount: invalid id" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());

    const bogus: c.ra8_mstp_t = @as(c.ra8_mstp_t, (7 << 8) | 0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mstp_enable(bogus));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mstp_disable(bogus));

    var ref: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mstp_get_refcount(bogus, &ref));

    const bogus2: c.ra8_mstp_t = @as(c.ra8_mstp_t, (0 << 8) | 33);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mstp_enable(bogus2));
}

test "ra8_mstp_get_refcount: NULL out_ref" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_mstp_get_refcount(c.k_ra8_mstp_sci0, null));
}

test "ra8_mstp_is_stopped: tracks live bit" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());

    var stopped: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_is_stopped(c.k_ra8_mstp_iic0, &stopped));
    try std.testing.expect(stopped);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_iic0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_is_stopped(c.k_ra8_mstp_iic0, &stopped));
    try std.testing.expect(!stopped);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_mstp_is_stopped(c.k_ra8_mstp_iic0, null));
}

test "ra8_mstp_enable: neighbor bits unchanged" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());

    const before: u32 = c.ra8_mstp().*.MSTPCRB;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_sci3));

    const after: u32 = c.ra8_mstp().*.MSTPCRB;
    const expected: u32 = before & ~(@as(u32, 1) << 28);
    try std.testing.expectEqual(expected, after);
}

test "ra8_mstp_enable: covers MSTPCRA..MSTPCRE" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_sram0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_sci0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_crc));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_adc16h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_gpt0));

    try std.testing.expect(!internalPeekBit(c.k_ra8_mstp_sram0));
    try std.testing.expect(!internalPeekBit(c.k_ra8_mstp_sci0));
    try std.testing.expect(!internalPeekBit(c.k_ra8_mstp_crc));
    try std.testing.expect(!internalPeekBit(c.k_ra8_mstp_adc16h));
    try std.testing.expect(!internalPeekBit(c.k_ra8_mstp_gpt0));
}

test "ra8_mstp_enable: refcount saturation rejected" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());

    for (0..k_t_module_sweep) |_| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_dmac0_dtc0));
    }
    var ref: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(c.k_ra8_mstp_dmac0_dtc0, &ref));
    try std.testing.expectEqual(@as(u8, 255), ref);

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_mstp_enable(c.k_ra8_mstp_dmac0_dtc0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(c.k_ra8_mstp_dmac0_dtc0, &ref));
    try std.testing.expectEqual(@as(u8, 255), ref);
}

test "ra8_mstp_is_stopped: invalid id rejected" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());

    var stopped: bool = false;
    const bogus: c.ra8_mstp_t = @as(c.ra8_mstp_t, (9 << 8) | 0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mstp_is_stopped(bogus, &stopped));
}

test "ra8_mstp_enable: readback timeout rolls the refcount back" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&c.ra8_mstp().*.MSTPCRB));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_mstp_enable(c.k_ra8_mstp_sci0));
    var ref: u8 = k_t_ref_unset;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(c.k_ra8_mstp_sci0, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&c.ra8_mstp().*.MSTPCRB, 2));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_sci0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(c.k_ra8_mstp_sci0, &ref));
    try std.testing.expectEqual(@as(u8, 1), ref);

    c.ra8_fake_mmio_reset();
}

test "ra8_mstp_disable: readback timeout keeps the module owned" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_sci0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&c.ra8_mstp().*.MSTPCRB));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_mstp_disable(c.k_ra8_mstp_sci0));
    var ref: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(c.k_ra8_mstp_sci0, &ref));
    try std.testing.expectEqual(@as(u8, 1), ref);

    c.ra8_fake_mmio_reset();
}

test "ra8_mstp_init: readback timeout on the last register surfaces" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&c.ra8_mstp().*.MSTPCRE));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_mstp_init());

    c.ra8_fake_mmio_reset();
}

test "priv_ra8_mstp_ns_mask_internal: reads PSAR, 0 for MSTPCRA" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(@as(u32, 0), c.priv_ra8_mstp_ns_mask_internal(@intCast(c.k_ra8_mstp_reg_a)));

    psarbPtr().* = k_t_psarb_usb_ns;
    try std.testing.expectEqual(k_t_psarb_usb_ns, c.priv_ra8_mstp_ns_mask_internal(@intCast(c.k_ra8_mstp_reg_b)));

    psarbPtr().* = 0;
    try std.testing.expectEqual(@as(u32, 0), c.priv_ra8_mstp_ns_mask_internal(@intCast(c.k_ra8_mstp_reg_b)));
}

test "ra8_mstp_init: succeeds with USB delegated Non-secure" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();

    psarbPtr().* = k_t_psarb_usb_ns;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());

    psarbPtr().* = 0;
}
