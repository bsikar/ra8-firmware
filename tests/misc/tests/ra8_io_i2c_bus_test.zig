// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_io_i2c_bus.c`.

const std = @import("std");
const c = @import("c");
const ra8_io = @import("ra8_io");
const soc = @import("soc_ra8");

const k_test_riic_ch: u8 = 0;
const k_test_riic_ch_oor: u8 = 3;
const k_test_i3c_ch: u8 = 0;
const k_test_i3c_ch_oor: u8 = 1;
const k_test_bus_hz: u32 = 400_000;
const k_test_pclk_hz: u32 = 50_000_000;
const k_test_pclka_hz: u32 = 60_000_000;
const k_test_periph_7b: u8 = 0x50;
const k_test_byte_a: u8 = 0xA5;
const k_test_byte_b: u8 = 0x5A;
const k_test_rx_byte: u8 = 0xC3;

const s_payload = [2]u8{ k_test_byte_a, k_test_byte_b };

fn internalPrep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn internalBringUpRiic() !void {
    const cfg: c.ra8_i2c_cfg_t = .{
        .bus_hz = k_test_bus_hz,
        .pclkb_hz = k_test_pclk_hz,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_test_riic_ch, &cfg));
    const reg = soc.i2c.ra8_i2c_regs(k_test_riic_ch).?;
    reg.*.ICSR2 = soc.i2c.k_ra8_i2c_msk_icsr2_tdre | soc.i2c.k_ra8_i2c_msk_icsr2_tend | soc.i2c.k_ra8_i2c_msk_icsr2_rdrf;
    reg.*.ICDRR = k_test_rx_byte;
}

fn internalBringUpI3cCompat() !void {
    const cfg: c.ra8_i3c_cfg_t = .{
        .mode = c.k_ra8_i3c_mode_i2c,
        .bus_hz = k_test_bus_hz,
        .pclka_hz = k_test_pclka_hz,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_init(k_test_i3c_ch, &cfg));
    const reg = soc.i3c_i2c.i3c_i2c_regs(k_test_i3c_ch).?;
    reg.*.NTST = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_tdbef0 | soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_rdbff0;
    reg.*.BCST = soc.i3c_i2c.k_ra8_i3c_i2c_msk_bcst_bfref;
}

test "ra8_io_i2c_bus: NULL handle + never-bound handle rejected" {
    internalPrep();

    var rx: u8 = 0;
    var ops: c.ra8_i2c_bus_ops_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_io_i2c_bus_write(null, k_test_periph_7b, &s_payload, 1, true),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_io_i2c_bus_read(null, k_test_periph_7b, &rx, 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_io_i2c_bus_transfer(null, k_test_periph_7b, &s_payload, 1, &rx, 1),
    );
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_i2c_bus_as_ops(null, &ops));

    const unbound: c.ra8_io_i2c_bus_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_io_i2c_bus_write(&unbound, k_test_periph_7b, &s_payload, 1, true),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_io_i2c_bus_read(&unbound, k_test_periph_7b, &rx, 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_io_i2c_bus_transfer(&unbound, k_test_periph_7b, &s_payload, 1, &rx, 1),
    );
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_io_i2c_bus_as_ops(&unbound, &ops));
}

test "ra8_io_i2c_bus: binder NULL / channel-range rejection" {
    internalPrep();

    var bus: c.ra8_io_i2c_bus_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_io.i2c_bus_riic.ra8_io_i2c_bus_bind_riic(null, k_test_riic_ch));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_io.i2c_bus_i3c_compat.ra8_io_i2c_bus_bind_i3c_compat(null, k_test_i3c_ch));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, ra8_io.i2c_bus_riic.ra8_io_i2c_bus_bind_riic(@ptrCast(&bus), k_test_riic_ch_oor));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, ra8_io.i2c_bus_i3c_compat.ra8_io_i2c_bus_bind_i3c_compat(@ptrCast(&bus), k_test_i3c_ch_oor));

    var rx: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_io_i2c_bus_read(&bus, k_test_periph_7b, &rx, 1),
    );

    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.i2c_bus_riic.ra8_io_i2c_bus_bind_riic(@ptrCast(&bus), k_test_riic_ch));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.i2c_bus_i3c_compat.ra8_io_i2c_bus_bind_i3c_compat(@ptrCast(&bus), k_test_i3c_ch));
}

test "ra8_io_i2c_bus: RIIC write / read / transfer forward" {
    internalPrep();
    try internalBringUpRiic();

    var bus: c.ra8_io_i2c_bus_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.i2c_bus_riic.ra8_io_i2c_bus_bind_riic(@ptrCast(&bus), k_test_riic_ch));
    const reg = soc.i2c.ra8_i2c_regs(k_test_riic_ch).?;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_i2c_bus_write(&bus, k_test_periph_7b, &s_payload, s_payload.len, true),
    );
    try std.testing.expect((reg.*.ICCR2 & soc.i2c.k_ra8_i2c_msk_iccr2_sp) != 0);

    reg.*.ICCR2 = 0;
    var rx: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_i2c_bus_read(&bus, k_test_periph_7b, &rx, 1));
    try std.testing.expectEqual(k_test_rx_byte, rx);
    try std.testing.expect((reg.*.ICCR2 & soc.i2c.k_ra8_i2c_msk_iccr2_sp) != 0);

    reg.*.ICDRR = k_test_rx_byte;
    var rd: u8 = 0;
    const cmd: u8 = k_test_byte_a;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_i2c_bus_transfer(&bus, k_test_periph_7b, &cmd, 1, &rd, 1),
    );
    try std.testing.expectEqual(k_test_rx_byte, rd);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_deinit(k_test_riic_ch));
}

test "ra8_io_i2c_bus: I3C-compat write / read / transfer forward" {
    internalPrep();
    try internalBringUpI3cCompat();

    var bus: c.ra8_io_i2c_bus_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.i2c_bus_i3c_compat.ra8_io_i2c_bus_bind_i3c_compat(@ptrCast(&bus), k_test_i3c_ch));
    const reg = soc.i3c_i2c.i3c_i2c_regs(k_test_i3c_ch).?;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_i2c_bus_write(&bus, k_test_periph_7b, &s_payload, s_payload.len, true),
    );
    try std.testing.expectEqual(@as(u32, soc.i3c_i2c.k_ra8_i3c_i2c_msk_cndctl_spcnd), reg.*.CNDCTL);

    reg.*.CNDCTL = 0;
    reg.*.NTST = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_tdbef0 | soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_rdbff0;
    reg.*.BCST = soc.i3c_i2c.k_ra8_i3c_i2c_msk_bcst_bfref;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_i2c_bus_write(&bus, k_test_periph_7b, &s_payload, s_payload.len, false),
    );
    try std.testing.expectEqual(@as(u32, 0), reg.*.CNDCTL & soc.i3c_i2c.k_ra8_i3c_i2c_msk_cndctl_spcnd);

    reg.*.NTST = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_tdbef0 | soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_rdbff0;
    reg.*.BCST = soc.i3c_i2c.k_ra8_i3c_i2c_msk_bcst_bfref;
    var rx: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_i2c_bus_read(&bus, k_test_periph_7b, &rx, 1));
    try std.testing.expectEqual(@as(u32, soc.i3c_i2c.k_ra8_i3c_i2c_msk_cndctl_spcnd), reg.*.CNDCTL);

    reg.*.NTST = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_tdbef0 | soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_rdbff0;
    reg.*.BCST = soc.i3c_i2c.k_ra8_i3c_i2c_msk_bcst_bfref;
    const cmd: u8 = k_test_byte_a;
    var rd: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_i2c_bus_transfer(&bus, k_test_periph_7b, &cmd, 1, &rd, 1),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_deinit(k_test_i3c_ch));
}

test "ra8_io_i2c_bus_as_ops: seam trampolines forward + guard" {
    internalPrep();
    try internalBringUpRiic();

    var bus: c.ra8_io_i2c_bus_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.i2c_bus_riic.ra8_io_i2c_bus_bind_riic(@ptrCast(&bus), k_test_riic_ch));

    var ops: c.ra8_i2c_bus_ops_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_i2c_bus_as_ops(&bus, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_i2c_bus_as_ops(&bus, &ops));
    try std.testing.expect(ops.write != null);
    try std.testing.expect(ops.read != null);
    try std.testing.expect(ops.transfer != null);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&bus)), ops.ctx);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        ops.write.?(ops.ctx, k_test_periph_7b, &s_payload, s_payload.len, true),
    );
    var rx: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, ops.read.?(ops.ctx, k_test_periph_7b, &rx, 1));
    try std.testing.expectEqual(k_test_rx_byte, rx);
    const cmd: u8 = k_test_byte_a;
    var rd: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, ops.transfer.?(ops.ctx, k_test_periph_7b, &cmd, 1, &rd, 1));

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ops.write.?(null, k_test_periph_7b, &s_payload, 1, true),
    );
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ops.read.?(null, k_test_periph_7b, &rx, 1));
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ops.transfer.?(null, k_test_periph_7b, &cmd, 1, &rd, 1),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_deinit(k_test_riic_ch));
}
