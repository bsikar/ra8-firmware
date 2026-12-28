// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_io_i2c_bus`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const ra8_io = @import("ra8_io");
const mocks = @import("ra8_test_mocks");
const p = @import("periph_test_helpers.zig");
const soc = @import("ra8_regs");

const test_riic_ch: u8 = 0;
const test_riic_ch_oor: u8 = 3;
const test_i3c_ch: u8 = 0;
const test_i3c_ch_oor: u8 = 1;
const test_bus_hz: u32 = 400_000;
const test_pclk_hz: u32 = 50_000_000;
const test_pclka_hz: u32 = 60_000_000;
const test_periph_7b: u8 = 0x50;
const test_byte_a: u8 = 0xA5;
const test_byte_b: u8 = 0x5A;
const test_rx_byte: u8 = 0xC3;

const payload = [2]u8{ test_byte_a, test_byte_b };

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn bringUpRiic() !void {
    const cfg: p.Ra8I2cCfg = .{
        .bus_hz = test_bus_hz,
        .pclkb_hz = test_pclk_hz,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_init(test_riic_ch, &cfg));
    const reg = soc.i2c.ra8_i2c_regs(test_riic_ch).?;
    reg.*.ICSR2 = soc.i2c.ra8_i2c_msk_icsr2_tdre | soc.i2c.ra8_i2c_msk_icsr2_tend | soc.i2c.ra8_i2c_msk_icsr2_rdrf;
    reg.*.ICDRR = test_rx_byte;
}

fn bringUpI3cCompat() !void {
    const cfg: p.Ra8I3cCfg = .{
        .mode = p.ra8_i3c_mode_i2c,
        .bus_hz = test_bus_hz,
        .pclka_hz = test_pclka_hz,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i3c_init(test_i3c_ch, &cfg));
    const reg = soc.i3c_i2c.i3c_i2c_regs(test_i3c_ch).?;
    reg.*.NTST = soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_tdbef0 | soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_rdbff0;
    reg.*.BCST = soc.i3c_i2c.ra8_i3c_i2c_msk_bcst_bfref;
}

test "ra8_io_i2c_bus: NULL handle + never-bound handle rejected" {
    prep();

    var rx: u8 = 0;
    var ops: p.Ra8I2cBusOps = .{};
    try std.testing.expectEqual(
        err.null_ptr,
        ra8_io.i2c_bus_mod.ra8_io_i2c_bus_write(null, test_periph_7b, &payload, 1, true),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        ra8_io.i2c_bus_mod.ra8_io_i2c_bus_read(null, test_periph_7b, @ptrCast(&rx), 1),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        ra8_io.abi.ra8_io_i2c_bus_transfer(null, test_periph_7b, &payload, 1, @ptrCast(&rx), 1),
    );
    try std.testing.expectEqual(err.null_ptr, ra8_io.abi.ra8_io_i2c_bus_as_ops(null, &ops));

    const unbound: p.Ra8IoI2cBus = .{};
    try std.testing.expectEqual(
        err.not_initialized,
        ra8_io.i2c_bus_mod.ra8_io_i2c_bus_write(&unbound, test_periph_7b, &payload, 1, true),
    );
    try std.testing.expectEqual(
        err.not_initialized,
        ra8_io.i2c_bus_mod.ra8_io_i2c_bus_read(&unbound, test_periph_7b, @ptrCast(&rx), 1),
    );
    try std.testing.expectEqual(
        err.not_initialized,
        ra8_io.abi.ra8_io_i2c_bus_transfer(&unbound, test_periph_7b, &payload, 1, @ptrCast(&rx), 1),
    );
    try std.testing.expectEqual(err.not_initialized, ra8_io.abi.ra8_io_i2c_bus_as_ops(&unbound, &ops));
}

test "ra8_io_i2c_bus: binder NULL / channel-range rejection" {
    prep();

    var bus: p.Ra8IoI2cBus = .{};
    try std.testing.expectEqual(err.null_ptr, ra8_io.abi.ra8_io_i2c_bus_bind_riic(null, test_riic_ch));
    try std.testing.expectEqual(err.null_ptr, ra8_io.abi.ra8_io_i2c_bus_bind_i3c(null, test_i3c_ch));
    try std.testing.expectEqual(err.invalid_arg, ra8_io.abi.ra8_io_i2c_bus_bind_riic(&bus, test_riic_ch_oor));
    try std.testing.expectEqual(err.invalid_arg, ra8_io.abi.ra8_io_i2c_bus_bind_i3c(&bus, test_i3c_ch_oor));

    var rx: u8 = 0;
    try std.testing.expectEqual(
        err.not_initialized,
        ra8_io.i2c_bus_mod.ra8_io_i2c_bus_read(&bus, test_periph_7b, @ptrCast(&rx), 1),
    );

    try std.testing.expectEqual(err.ok, ra8_io.abi.ra8_io_i2c_bus_bind_riic(&bus, test_riic_ch));
    try std.testing.expectEqual(err.ok, ra8_io.abi.ra8_io_i2c_bus_bind_i3c(&bus, test_i3c_ch));
}

test "ra8_io_i2c_bus: RIIC write / read / transfer forward" {
    prep();
    try bringUpRiic();

    var bus: p.Ra8IoI2cBus = .{};
    try std.testing.expectEqual(err.ok, ra8_io.abi.ra8_io_i2c_bus_bind_riic(&bus, test_riic_ch));
    const reg = soc.i2c.ra8_i2c_regs(test_riic_ch).?;

    try std.testing.expectEqual(
        err.ok,
        ra8_io.i2c_bus_mod.ra8_io_i2c_bus_write(&bus, test_periph_7b, &payload, payload.len, true),
    );
    try std.testing.expect((reg.*.ICCR2 & soc.i2c.ra8_i2c_msk_iccr2_sp) != 0);

    reg.*.ICCR2 = 0;
    var rx: u8 = 0;
    try std.testing.expectEqual(err.ok, ra8_io.i2c_bus_mod.ra8_io_i2c_bus_read(&bus, test_periph_7b, @ptrCast(&rx), 1));
    try std.testing.expectEqual(test_rx_byte, rx);
    try std.testing.expect((reg.*.ICCR2 & soc.i2c.ra8_i2c_msk_iccr2_sp) != 0);

    reg.*.ICDRR = test_rx_byte;
    var rd: u8 = 0;
    const cmd: u8 = test_byte_a;
    try std.testing.expectEqual(
        err.ok,
        ra8_io.abi.ra8_io_i2c_bus_transfer(&bus, test_periph_7b, @ptrCast(&cmd), 1, @ptrCast(&rd), 1),
    );
    try std.testing.expectEqual(test_rx_byte, rd);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_deinit(test_riic_ch));
}

test "ra8_io_i2c_bus: I3C-compat write / read / transfer forward" {
    prep();
    try bringUpI3cCompat();

    var bus: p.Ra8IoI2cBus = .{};
    try std.testing.expectEqual(err.ok, ra8_io.abi.ra8_io_i2c_bus_bind_i3c(&bus, test_i3c_ch));
    const reg = soc.i3c_i2c.i3c_i2c_regs(test_i3c_ch).?;

    try std.testing.expectEqual(
        err.ok,
        ra8_io.i2c_bus_mod.ra8_io_i2c_bus_write(&bus, test_periph_7b, &payload, payload.len, true),
    );
    try std.testing.expectEqual(@as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_cndctl_spcnd), reg.*.CNDCTL);

    reg.*.CNDCTL = 0;
    reg.*.NTST = soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_tdbef0 | soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_rdbff0;
    reg.*.BCST = soc.i3c_i2c.ra8_i3c_i2c_msk_bcst_bfref;
    try std.testing.expectEqual(
        err.ok,
        ra8_io.i2c_bus_mod.ra8_io_i2c_bus_write(&bus, test_periph_7b, &payload, payload.len, false),
    );
    try std.testing.expectEqual(@as(u32, 0), reg.*.CNDCTL & soc.i3c_i2c.ra8_i3c_i2c_msk_cndctl_spcnd);

    reg.*.NTST = soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_tdbef0 | soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_rdbff0;
    reg.*.BCST = soc.i3c_i2c.ra8_i3c_i2c_msk_bcst_bfref;
    var rx: u8 = 0;
    try std.testing.expectEqual(err.ok, ra8_io.i2c_bus_mod.ra8_io_i2c_bus_read(&bus, test_periph_7b, @ptrCast(&rx), 1));
    try std.testing.expectEqual(@as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_cndctl_spcnd), reg.*.CNDCTL);

    reg.*.NTST = soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_tdbef0 | soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_rdbff0;
    reg.*.BCST = soc.i3c_i2c.ra8_i3c_i2c_msk_bcst_bfref;
    const cmd: u8 = test_byte_a;
    var rd: u8 = 0;
    try std.testing.expectEqual(
        err.ok,
        ra8_io.abi.ra8_io_i2c_bus_transfer(&bus, test_periph_7b, @ptrCast(&cmd), 1, @ptrCast(&rd), 1),
    );

    try std.testing.expectEqual(err.ok, hal.direct.ra8_i3c_deinit(test_i3c_ch));
}

test "ra8_io_i2c_bus_as_ops: seam trampolines forward + guard" {
    prep();
    try bringUpRiic();

    var bus: p.Ra8IoI2cBus = .{};
    try std.testing.expectEqual(err.ok, ra8_io.abi.ra8_io_i2c_bus_bind_riic(&bus, test_riic_ch));

    var ops: p.Ra8I2cBusOps = .{};
    try std.testing.expectEqual(err.null_ptr, ra8_io.abi.ra8_io_i2c_bus_as_ops(&bus, null));
    try std.testing.expectEqual(err.ok, ra8_io.abi.ra8_io_i2c_bus_as_ops(&bus, &ops));
    try std.testing.expect(ops.write != null);
    try std.testing.expect(ops.read != null);
    try std.testing.expect(ops.transfer != null);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&bus)), ops.ctx);

    try std.testing.expectEqual(
        err.ok,
        ops.write.?(ops.ctx, test_periph_7b, &payload, payload.len, true),
    );
    var rx: u8 = 0;
    try std.testing.expectEqual(err.ok, ops.read.?(ops.ctx, test_periph_7b, @ptrCast(&rx), 1));
    try std.testing.expectEqual(test_rx_byte, rx);
    const cmd: u8 = test_byte_a;
    var rd: u8 = 0;
    try std.testing.expectEqual(err.ok, ops.transfer.?(ops.ctx, test_periph_7b, @ptrCast(&cmd), 1, @ptrCast(&rd), 1));

    try std.testing.expectEqual(
        err.null_ptr,
        ops.write.?(null, test_periph_7b, &payload, 1, true),
    );
    try std.testing.expectEqual(err.null_ptr, ops.read.?(null, test_periph_7b, @ptrCast(&rx), 1));
    try std.testing.expectEqual(
        err.null_ptr,
        ops.transfer.?(null, test_periph_7b, @ptrCast(&cmd), 1, @ptrCast(&rd), 1),
    );

    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_deinit(test_riic_ch));
}
