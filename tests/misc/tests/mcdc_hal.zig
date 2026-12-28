// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `mcdc_hal`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const fw_gfx = @import("fw_gfx");
const fw_jpeg = @import("fw_jpeg");
const p = @import("periph_test_helpers.zig");

const ra8_gfx_format_rgb565: u8 = 2;
const soc = @import("ra8_regs");

const gfx_dim: i32 = 64;
const gfx_src_dim: i32 = 8;
const gfx_on: i32 = 3;
const gfx_off: i32 = 100;
const gfx_bad_span: i32 = 0;
const gfx_gray: u8 = 0xD0;
const gfx_bg: u32 = 0x000000FF;

var gfx_fb: [@as(usize, gfx_dim) * @as(usize, gfx_dim) * 2]u8 = @splat(0);
var state_gfx_gray: [@as(usize, gfx_src_dim) * @as(usize, gfx_src_dim)]u8 = @splat(0);

test "fw_gfx_blit_gray8 MC/DC: (src==null)||(w<=0)||(h<=0)" {
    try std.testing.expectEqual(
        err.ok,
        fw_gfx.abi.fw_gfx_init(&gfx_fb, @intCast(gfx_dim), @intCast(gfx_dim), ra8_gfx_format_rgb565),
    );
    try std.testing.expectEqual(err.ok, fw_gfx.abi.fw_gfx_reset_clip());
    try std.testing.expectEqual(err.ok, fw_gfx.abi.fw_gfx_clear(gfx_bg));
    @memset(&state_gfx_gray, gfx_gray);

    try std.testing.expectEqual(
        err.ok,
        fw_gfx.abi.fw_gfx_blit_gray8(&state_gfx_gray, gfx_src_dim, gfx_src_dim, gfx_on, gfx_on),
    );
    try std.testing.expectEqual(
        err.invalid_arg,
        fw_gfx.abi.fw_gfx_blit_gray8(null, gfx_src_dim, gfx_src_dim, gfx_on, gfx_on),
    );
    try std.testing.expectEqual(
        err.invalid_arg,
        fw_gfx.abi.fw_gfx_blit_gray8(&state_gfx_gray, gfx_bad_span, gfx_src_dim, gfx_on, gfx_on),
    );
    try std.testing.expectEqual(
        err.invalid_arg,
        fw_gfx.abi.fw_gfx_blit_gray8(&state_gfx_gray, gfx_src_dim, gfx_bad_span, gfx_on, gfx_on),
    );
}

test "fw_gfx_blit_gray8 MC/DC: (x0<x1) && (y0<y1)" {
    try std.testing.expectEqual(
        err.ok,
        fw_gfx.abi.fw_gfx_init(&gfx_fb, @intCast(gfx_dim), @intCast(gfx_dim), ra8_gfx_format_rgb565),
    );
    try std.testing.expectEqual(err.ok, fw_gfx.abi.fw_gfx_reset_clip());
    @memset(&state_gfx_gray, gfx_gray);

    const probe_idx: usize = ((@as(usize, gfx_on) * @as(usize, gfx_dim)) + @as(usize, gfx_on)) * 2;

    try std.testing.expectEqual(err.ok, fw_gfx.abi.fw_gfx_clear(gfx_bg));
    const base_v1 = gfx_fb[probe_idx];
    try std.testing.expectEqual(
        err.ok,
        fw_gfx.abi.fw_gfx_blit_gray8(&state_gfx_gray, gfx_src_dim, gfx_src_dim, gfx_on, gfx_on),
    );
    try std.testing.expect(gfx_fb[probe_idx] != base_v1);

    try std.testing.expectEqual(err.ok, fw_gfx.abi.fw_gfx_clear(gfx_bg));
    const base_v2 = gfx_fb[probe_idx];
    try std.testing.expectEqual(
        err.ok,
        fw_gfx.abi.fw_gfx_blit_gray8(&state_gfx_gray, gfx_src_dim, gfx_src_dim, gfx_off, gfx_on),
    );
    try std.testing.expectEqual(base_v2, gfx_fb[probe_idx]);

    try std.testing.expectEqual(err.ok, fw_gfx.abi.fw_gfx_clear(gfx_bg));
    const base_v3 = gfx_fb[probe_idx];
    try std.testing.expectEqual(
        err.ok,
        fw_gfx.abi.fw_gfx_blit_gray8(&state_gfx_gray, gfx_src_dim, gfx_src_dim, gfx_on, gfx_off),
    );
    try std.testing.expectEqual(base_v3, gfx_fb[probe_idx]);
}

const i2c_ch: u8 = 0;
const i2c_periph: u8 = 0x50;
const i2c_pclkb_hz: u32 = 50_000_000;

const i2c_cfg: p.Ra8I2cCfg = .{
    .bus_hz = p.ra8_i2c_speed_standard,
    .pclkb_hz = i2c_pclkb_hz,
};

const i2c_payload = [_]u8{0xA5};

fn i2cPrimeAll(channel: u8) void {
    const reg: *volatile soc.i2c.RI2cRegs = @ptrCast(soc.i2c.ra8_i2c_regs(channel).?);
    reg.ICSR2 = @intCast(
        soc.i2c.ra8_i2c_msk_icsr2_tdre | soc.i2c.ra8_i2c_msk_icsr2_tend | soc.i2c.ra8_i2c_msk_icsr2_rdrf,
    );
}

test "i2c MC/DC: internal_i2c_finish_tx (err!=ok) || send_stop" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_init(i2c_ch, &i2c_cfg));
    i2cPrimeAll(i2c_ch);
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_i2c_write(i2c_ch, i2c_periph, &i2c_payload, i2c_payload.len, false),
    );

    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_init(i2c_ch, &i2c_cfg));
    i2cPrimeAll(i2c_ch);
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_i2c_write(i2c_ch, i2c_periph, &i2c_payload, i2c_payload.len, true),
    );
    const reg2: *const volatile soc.i2c.RI2cRegs = @ptrCast(soc.i2c.ra8_i2c_regs(i2c_ch).?);
    try std.testing.expect((reg2.ICCR2 & @as(u8, @intCast(soc.i2c.ra8_i2c_msk_iccr2_sp))) != 0);

    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_init(i2c_ch, &i2c_cfg));
    const reg3: *volatile soc.i2c.RI2cRegs = @ptrCast(soc.i2c.ra8_i2c_regs(i2c_ch).?);
    reg3.ICSR2 = @intCast(soc.i2c.ra8_i2c_msk_icsr2_tdre);
    try std.testing.expectEqual(
        err.hw_timeout,
        hal.abi.ra8_i2c_write(i2c_ch, i2c_periph, &i2c_payload, i2c_payload.len, false),
    );
    try std.testing.expect((reg3.ICCR2 & @as(u8, @intCast(soc.i2c.ra8_i2c_msk_iccr2_sp))) != 0);
}

const tgt_ch: u8 = 0;
const tgt_addr: u8 = 0x42;
const tgt_byte: u8 = 0xAB;
const tgt_cap: u32 = 3;
const tgt_cap_big: u32 = 8;
const tgt_buf: usize = 8;

fn tgtMakeCfg() p.Ra8I2cPeripheralCfg {
    return .{
        .own_addr_7b = tgt_addr,
        .slot = p.ra8_i2c_peripheral_slot_0,
        .general_call = false,
        .clock_stretch = false,
        .irq_enable = false,
    };
}

fn tgtPrep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_i2c_peripheral_deinit(tgt_ch);
}

test "i2c-target MC/DC: drain (rdrf) && (count<capacity)" {
    var buf: [tgt_buf]u8 = @splat(0);
    var got: u32 = 0;
    const cfg = tgtMakeCfg();

    tgtPrep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(tgt_ch, &cfg));
    const reg1: *volatile soc.i2c.RI2cRegs = @ptrCast(soc.i2c.ra8_i2c_regs(tgt_ch).?);
    reg1.ICSR2 = @intCast(soc.i2c.ra8_i2c_msk_icsr2_rdrf | soc.i2c.ra8_i2c_msk_icsr2_stop);
    reg1.ICDRR = tgt_byte;
    got = 0;
    try std.testing.expectEqual(
        err.ok,
        hal.abi.i2c_target_drain_rx(@ptrCast(reg1), &buf, tgt_cap_big, &got),
    );
    try std.testing.expectEqual(@as(u32, 1), got);
    try std.testing.expectEqual(tgt_byte, buf[0]);

    tgtPrep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(tgt_ch, &cfg));
    const reg2: *volatile soc.i2c.RI2cRegs = @ptrCast(soc.i2c.ra8_i2c_regs(tgt_ch).?);
    reg2.ICSR2 = @intCast(soc.i2c.ra8_i2c_msk_icsr2_stop);
    got = 0;
    try std.testing.expectEqual(
        err.ok,
        hal.abi.i2c_target_drain_rx(@ptrCast(reg2), &buf, tgt_cap_big, &got),
    );
    try std.testing.expectEqual(@as(u32, 0), got);

    tgtPrep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(tgt_ch, &cfg));
    const reg3: *volatile soc.i2c.RI2cRegs = @ptrCast(soc.i2c.ra8_i2c_regs(tgt_ch).?);
    reg3.ICSR2 = @intCast(soc.i2c.ra8_i2c_msk_icsr2_rdrf);
    reg3.ICDRR = tgt_byte;
    got = 0;
    try std.testing.expectEqual(
        err.ok,
        hal.abi.i2c_target_drain_rx(@ptrCast(reg3), &buf, tgt_cap, &got),
    );
    try std.testing.expectEqual(tgt_cap, got);
}

const jpeg_out_len: usize = 64;
const jm_sof2: u8 = 0xC2;
const jm_lo: u8 = 0xBF;
const jm_hi: u8 = 0xD0;
const jm_dht: u8 = 0xC4;
const jm_jpg: u8 = 0xC8;

var jpeg_out: [jpeg_out_len]u8 = @splat(0);

fn jpegDecodeMarker(marker_lo: u8) err.Err {
    const stream = [_]u8{ 0xFF, 0xD8, 0xFF, marker_lo, 0x00, 0x00, 0x00, 0x00 };
    var w: u16 = 0;
    var h: u16 = 0;
    return fw_jpeg.decodeCode(&stream, stream.len, &jpeg_out, jpeg_out_len, &w, &h);
}

test "jpeg MC/DC: unsupported-SOFn 4-condition classifier" {
    try std.testing.expectEqual(err.not_supported, jpegDecodeMarker(jm_sof2));
    try std.testing.expect(jpegDecodeMarker(jm_lo) != err.ok);
    try std.testing.expect(jpegDecodeMarker(jm_lo) != err.not_supported);
    try std.testing.expect(jpegDecodeMarker(jm_hi) != err.ok);
    try std.testing.expect(jpegDecodeMarker(jm_hi) != err.not_supported);
    try std.testing.expect(jpegDecodeMarker(jm_dht) != err.not_supported);
    try std.testing.expect(jpegDecodeMarker(jm_jpg) != err.not_supported);
}
