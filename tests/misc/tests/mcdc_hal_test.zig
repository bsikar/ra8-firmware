// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_mcdc_hal.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");

const k_gfx_dim: i32 = 64;
const k_gfx_src_dim: i32 = 8;
const k_gfx_on: i32 = 3;
const k_gfx_off: i32 = 100;
const k_gfx_bad_span: i32 = 0;
const k_gfx_gray: u8 = 0xD0;
const k_gfx_bg: u32 = 0x000000FF;

var s_gfx_fb: [@as(usize, k_gfx_dim) * @as(usize, k_gfx_dim) * 2]u8 = @splat(0);
var s_gfx_gray: [@as(usize, k_gfx_src_dim) * @as(usize, k_gfx_src_dim)]u8 = @splat(0);

test "fw_gfx_blit_gray8 MC/DC: (src==null)||(w<=0)||(h<=0)" {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&s_gfx_fb, @intCast(k_gfx_dim), @intCast(k_gfx_dim), c.k_ra8_gfx_format_rgb565),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_reset_clip());
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_clear(k_gfx_bg));
    @memset(&s_gfx_gray, k_gfx_gray);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_blit_gray8(&s_gfx_gray, k_gfx_src_dim, k_gfx_src_dim, k_gfx_on, k_gfx_on),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_gfx_blit_gray8(null, k_gfx_src_dim, k_gfx_src_dim, k_gfx_on, k_gfx_on),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_gfx_blit_gray8(&s_gfx_gray, k_gfx_bad_span, k_gfx_src_dim, k_gfx_on, k_gfx_on),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_gfx_blit_gray8(&s_gfx_gray, k_gfx_src_dim, k_gfx_bad_span, k_gfx_on, k_gfx_on),
    );
}

test "fw_gfx_blit_gray8 MC/DC: (x0<x1) && (y0<y1)" {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&s_gfx_fb, @intCast(k_gfx_dim), @intCast(k_gfx_dim), c.k_ra8_gfx_format_rgb565),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_reset_clip());
    @memset(&s_gfx_gray, k_gfx_gray);

    const probe_idx: usize = ((@as(usize, k_gfx_on) * @as(usize, k_gfx_dim)) + @as(usize, k_gfx_on)) * 2;

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_clear(k_gfx_bg));
    const base_v1 = s_gfx_fb[probe_idx];
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_blit_gray8(&s_gfx_gray, k_gfx_src_dim, k_gfx_src_dim, k_gfx_on, k_gfx_on),
    );
    try std.testing.expect(s_gfx_fb[probe_idx] != base_v1);

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_clear(k_gfx_bg));
    const base_v2 = s_gfx_fb[probe_idx];
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_blit_gray8(&s_gfx_gray, k_gfx_src_dim, k_gfx_src_dim, k_gfx_off, k_gfx_on),
    );
    try std.testing.expectEqual(base_v2, s_gfx_fb[probe_idx]);

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_clear(k_gfx_bg));
    const base_v3 = s_gfx_fb[probe_idx];
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_blit_gray8(&s_gfx_gray, k_gfx_src_dim, k_gfx_src_dim, k_gfx_on, k_gfx_off),
    );
    try std.testing.expectEqual(base_v3, s_gfx_fb[probe_idx]);
}

const k_i2c_ch: u8 = 0;
const k_i2c_periph: u8 = 0x50;
const k_i2c_pclkb_hz: u32 = 50_000_000;

const s_i2c_cfg: c.ra8_i2c_cfg_t = .{
    .bus_hz = c.k_ra8_i2c_speed_standard,
    .pclkb_hz = k_i2c_pclkb_hz,
};

const s_i2c_payload = [_]u8{0xA5};

fn internalI2cPrimeAll(channel: u8) void {
    const reg: *volatile soc.i2c.r_i2c_regs_t = @ptrCast(soc.i2c.ra8_i2c_regs(channel).?);
    reg.ICSR2 = @intCast(
        soc.i2c.k_ra8_i2c_msk_icsr2_tdre | soc.i2c.k_ra8_i2c_msk_icsr2_tend | soc.i2c.k_ra8_i2c_msk_icsr2_rdrf,
    );
}

test "i2c MC/DC: internal_i2c_finish_tx (err!=ok) || send_stop" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_i2c_ch, &s_i2c_cfg));
    internalI2cPrimeAll(k_i2c_ch);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i2c_write(k_i2c_ch, k_i2c_periph, &s_i2c_payload, s_i2c_payload.len, false),
    );

    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_i2c_ch, &s_i2c_cfg));
    internalI2cPrimeAll(k_i2c_ch);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i2c_write(k_i2c_ch, k_i2c_periph, &s_i2c_payload, s_i2c_payload.len, true),
    );
    const reg2: *const volatile soc.i2c.r_i2c_regs_t = @ptrCast(soc.i2c.ra8_i2c_regs(k_i2c_ch).?);
    try std.testing.expect((reg2.ICCR2 & @as(u8, @intCast(soc.i2c.k_ra8_i2c_msk_iccr2_sp))) != 0);

    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_i2c_ch, &s_i2c_cfg));
    const reg3: *volatile soc.i2c.r_i2c_regs_t = @ptrCast(soc.i2c.ra8_i2c_regs(k_i2c_ch).?);
    reg3.ICSR2 = @intCast(soc.i2c.k_ra8_i2c_msk_icsr2_tdre);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_i2c_write(k_i2c_ch, k_i2c_periph, &s_i2c_payload, s_i2c_payload.len, false),
    );
    try std.testing.expect((reg3.ICCR2 & @as(u8, @intCast(soc.i2c.k_ra8_i2c_msk_iccr2_sp))) != 0);
}

const k_tgt_ch: u8 = 0;
const k_tgt_addr: u8 = 0x42;
const k_tgt_byte: u8 = 0xAB;
const k_tgt_cap: u32 = 3;
const k_tgt_cap_big: u32 = 8;
const k_tgt_buf: usize = 8;

fn internalTgtMakeCfg() c.ra8_i2c_peripheral_cfg_t {
    return .{
        .own_addr_7b = k_tgt_addr,
        .slot = c.k_ra8_i2c_peripheral_slot_0,
        .general_call = false,
        .clock_stretch = false,
        .irq_enable = false,
    };
}

fn internalTgtPrep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_i2c_peripheral_deinit(k_tgt_ch);
}

test "i2c-target MC/DC: drain (rdrf) && (count<capacity)" {
    var buf: [k_tgt_buf]u8 = @splat(0);
    var got: u32 = 0;
    const cfg = internalTgtMakeCfg();

    internalTgtPrep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_tgt_ch, &cfg));
    const reg1: *volatile soc.i2c.r_i2c_regs_t = @ptrCast(soc.i2c.ra8_i2c_regs(k_tgt_ch).?);
    reg1.ICSR2 = @intCast(soc.i2c.k_ra8_i2c_msk_icsr2_rdrf | soc.i2c.k_ra8_i2c_msk_icsr2_stop);
    reg1.ICDRR = k_tgt_byte;
    got = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_ra8_i2c_internal_target_drain_rx(@ptrCast(reg1), &buf, k_tgt_cap_big, &got),
    );
    try std.testing.expectEqual(@as(u32, 1), got);
    try std.testing.expectEqual(k_tgt_byte, buf[0]);

    internalTgtPrep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_tgt_ch, &cfg));
    const reg2: *volatile soc.i2c.r_i2c_regs_t = @ptrCast(soc.i2c.ra8_i2c_regs(k_tgt_ch).?);
    reg2.ICSR2 = @intCast(soc.i2c.k_ra8_i2c_msk_icsr2_stop);
    got = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_ra8_i2c_internal_target_drain_rx(@ptrCast(reg2), &buf, k_tgt_cap_big, &got),
    );
    try std.testing.expectEqual(@as(u32, 0), got);

    internalTgtPrep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_tgt_ch, &cfg));
    const reg3: *volatile soc.i2c.r_i2c_regs_t = @ptrCast(soc.i2c.ra8_i2c_regs(k_tgt_ch).?);
    reg3.ICSR2 = @intCast(soc.i2c.k_ra8_i2c_msk_icsr2_rdrf);
    reg3.ICDRR = k_tgt_byte;
    got = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_ra8_i2c_internal_target_drain_rx(@ptrCast(reg3), &buf, k_tgt_cap, &got),
    );
    try std.testing.expectEqual(k_tgt_cap, got);
}

const k_jpeg_out_len: usize = 64;
const k_jm_sof2: u8 = 0xC2;
const k_jm_lo: u8 = 0xBF;
const k_jm_hi: u8 = 0xD0;
const k_jm_dht: u8 = 0xC4;
const k_jm_jpg: u8 = 0xC8;

var s_jpeg_out: [k_jpeg_out_len]u8 = @splat(0);

fn internalJpegDecodeMarker(marker_lo: u8) c.ra8_err_t {
    const stream = [_]u8{ 0xFF, 0xD8, 0xFF, marker_lo, 0x00, 0x00, 0x00, 0x00 };
    var w: u16 = 0;
    var h: u16 = 0;
    return c.fw_jpeg_sw_decode(&stream, stream.len, &s_jpeg_out, k_jpeg_out_len, &w, &h);
}

test "jpeg MC/DC: unsupported-SOFn 4-condition classifier" {
    try std.testing.expectEqual(c.k_ra8_err_not_supported, internalJpegDecodeMarker(k_jm_sof2));
    try std.testing.expect(internalJpegDecodeMarker(k_jm_lo) != c.k_ra8_ok);
    try std.testing.expect(internalJpegDecodeMarker(k_jm_lo) != c.k_ra8_err_not_supported);
    try std.testing.expect(internalJpegDecodeMarker(k_jm_hi) != c.k_ra8_ok);
    try std.testing.expect(internalJpegDecodeMarker(k_jm_hi) != c.k_ra8_err_not_supported);
    try std.testing.expect(internalJpegDecodeMarker(k_jm_dht) != c.k_ra8_err_not_supported);
    try std.testing.expect(internalJpegDecodeMarker(k_jm_jpg) != c.k_ra8_err_not_supported);
}
