// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_epaper.c`.

const std = @import("std");
const c = @import("misc_part2_test_compat");
const ra8_io = @import("ra8_io");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_epaper_dimension_over_max: u16 = 0xFFFF;
const k_epaper_test_pclka_hz: u32 = 100000000;
const k_epaper_test_baud_hz: u32 = 12000000;
const k_epaper_test_panel_w: u16 = 800;
const k_epaper_test_panel_h: u16 = 600;
const k_epaper_test_buf_pixels: usize = 64;
const k_epaper_test_vcom_mv: u16 = 1530;
const k_epaper_test_bad_wf: u8 = 200;
const k_epaper_test_vcom_loopback: u16 = 0xFFFF;

const k_epaper_align_panel_w: u16 = 1448;
const k_epaper_align_unaligned_x: u16 = 17;
const k_epaper_align_block_x: u16 = 40;
const k_epaper_align_span_w: u16 = 40;
const k_epaper_align_past_edge_x: u16 = 1440;

const k_epaper_bytes_1bpp_8x8: usize = 8;
const k_epaper_bytes_4bpp_8x8: usize = 32;
const k_epaper_bytes_8bpp_8x8: usize = 64;

var s_bus: c.ra8_io_spi_bus_t = std.mem.zeroes(c.ra8_io_spi_bus_t);
var s_bus_ops: c.ra8_spi_bus_ops_t = std.mem.zeroes(c.ra8_spi_bus_ops_t);

fn pinPort(pin: soc.common.ra8_port_pin_t) soc.common.ra8_port_t {
    return @intCast((pin >> 8) & 0xFF);
}

fn pinIndex(pin: soc.common.ra8_port_pin_t) soc.common.ra8_pin_t {
    return @intCast(pin & 0xFF);
}

fn makeCfg() hal.epaper.Cfg {
    return .{
        .bus = .{ .xfer8 = @ptrCast(s_bus_ops.xfer8), .ctx = s_bus_ops.ctx },
        .waveform = .{ .init = 0, .du = 1, .gc16 = 2, .a2 = 4 },
        .reset_pin = 0,
        .busy_pin = 0,
        .panel_width = k_epaper_test_panel_w,
        .panel_height = k_epaper_test_panel_h,
    };
}

fn prep() !void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = hal.epaper.ra8_epaper_sleep();
    _ = c.ra8_mstp_init();

    const spi_cfg: c.ra8_spi_cfg_t = .{
        .baud_hz = k_epaper_test_baud_hz,
        .pclka_hz = k_epaper_test_pclka_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_init(0, &spi_cfg));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.spi_bus_spi_b.ra8_io_spi_bus_bind_spi_b(@ptrCast(&s_bus), 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_spi_bus_as_ops(&s_bus, &s_bus_ops));
}

fn stageSpsrReady() void {
    const both: u32 = @as(u32, soc.spi.k_ra8_spsr_mask_sptef) | @as(u32, soc.spi.k_ra8_spsr_mask_sprf);
    for (0..2) |ch| {
        const reg = soc.spi.ra8_spi(@intCast(ch));
        if (reg != null) {
            reg.?.SPSR = both;
        }
    }
}

fn grantVcomPermit() !void {
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_set_vcom(k_epaper_test_vcom_loopback));
    try std.testing.expect(hal.epaper.ra8_epaper_vcom_verified());
}

test "epaper: init null cfg" {
    try prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.epaper.ra8_epaper_init(null));
}

test "epaper: init bad cfg" {
    try prep();
    var cfg = makeCfg();

    cfg.bus.xfer8 = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_init(&cfg));
    cfg.bus.xfer8 = s_bus_ops.xfer8;

    cfg.panel_width = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_init(&cfg));
    cfg.panel_width = k_epaper_test_panel_w;

    cfg.panel_height = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_init(&cfg));
}

test "epaper: calls before init" {
    try prep();
    const area: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 1, .height = 1 };
    const buf: u8 = 0x80;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        hal.epaper.ra8_epaper_load_image(&area, @ptrCast(&buf), 1, hal.epaper.pf_8bpp, hal.epaper.endian_little),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.epaper.ra8_epaper_display_area(&area, hal.epaper.wf_gc16));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.epaper.ra8_epaper_sleep());
}

test "epaper: happy path" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.epaper.ra8_epaper_init(&cfg));

    const pixels: [k_epaper_test_buf_pixels]u8 = @splat(0);
    const area: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 8, .height = 8 };
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        hal.epaper.ra8_epaper_load_image(&area, &pixels, 1, hal.epaper.pf_8bpp, hal.epaper.endian_little),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.epaper.ra8_epaper_load_image(null, &pixels, pixels.len, hal.epaper.pf_8bpp, hal.epaper.endian_little),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.epaper.ra8_epaper_load_image(&area, null, pixels.len, hal.epaper.pf_8bpp, hal.epaper.endian_little),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.epaper.ra8_epaper_load_image(&area, &pixels, pixels.len, hal.epaper.pf_8bpp, hal.epaper.endian_little),
    );
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, hal.epaper.ra8_epaper_display_area(&area, hal.epaper.wf_gc16));
    try grantVcomPermit();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(@ptrCast(&s_bus), 2));
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_display_area(&area, hal.epaper.wf_gc16));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.epaper.ra8_epaper_display_area(null, hal.epaper.wf_gc16));
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_sleep());

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.epaper.ra8_epaper_display_area(&area, hal.epaper.wf_gc16));
}

test "epaper display_area LUT poll timeout (real seam poll)" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));

    try grantVcomPermit();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(@ptrCast(&s_bus)));
    const area: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 8, .height = 8 };
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.epaper.ra8_epaper_display_area(&area, hal.epaper.wf_gc16));
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_sleep());
}

test "epaper HRDY wait timeout (real seam poll)" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));

    try grantVcomPermit();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fake_mmio_fail_wait(@ptrCast(&soc.port.ra8_port(pinPort(cfg.busy_pin)).?.PCNTR2)),
    );
    const area: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 8, .height = 8 };
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.epaper.ra8_epaper_display_area(&area, hal.epaper.wf_gc16));

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_sleep());
}

test "epaper init pulses /RESET for real on host" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    const port = soc.port.ra8_port(pinPort(cfg.reset_pin)).?;
    const pin_mask: u32 = @as(u32, 1) << @intCast(pinIndex(cfg.reset_pin));

    port.*.PCNTR3 = pin_mask << soc.port.k_ra8_pcntr_high_half_shift;
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));
    try std.testing.expectEqual(pin_mask, port.*.PCNTR3);
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_sleep());
}

test "epaper MC/DC: validate_cfg 5-cond + load_image 2-cond" {
    try prep();
    stageSpsrReady();
    var cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_sleep());

    cfg = makeCfg();
    cfg.bus.xfer8 = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_init(&cfg));
    cfg = makeCfg();
    cfg.panel_width = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_init(&cfg));
    cfg = makeCfg();
    cfg.panel_height = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_init(&cfg));
    cfg = makeCfg();
    cfg.panel_width = k_epaper_dimension_over_max;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_init(&cfg));
    cfg = makeCfg();
    cfg.panel_height = k_epaper_dimension_over_max;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_init(&cfg));

    try prep();
    stageSpsrReady();
    cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));
    const pixels: [k_epaper_test_buf_pixels]u8 = @splat(0);
    const area_8x8: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 8, .height = 8 };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.epaper.ra8_epaper_load_image(&area_8x8, &pixels, pixels.len, hal.epaper.pf_8bpp, hal.epaper.endian_little),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        hal.epaper.ra8_epaper_load_image(&area_8x8, &pixels, 1, hal.epaper.pf_8bpp, hal.epaper.endian_little),
    );
    const area_0x0: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 0, .height = 0 };
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        hal.epaper.ra8_epaper_load_image(&area_0x0, &pixels, 0, hal.epaper.pf_8bpp, hal.epaper.endian_little),
    );
    _ = hal.epaper.ra8_epaper_sleep();
}

test "epaper: bits_per_pixel + image_bytes" {
    try std.testing.expectEqual(@as(u8, 1), hal.epaper.ra8_epaper_bits_per_pixel(hal.epaper.pf_1bpp));
    try std.testing.expectEqual(@as(u8, 2), hal.epaper.ra8_epaper_bits_per_pixel(hal.epaper.pf_2bpp));
    try std.testing.expectEqual(@as(u8, 4), hal.epaper.ra8_epaper_bits_per_pixel(hal.epaper.pf_4bpp));
    try std.testing.expectEqual(@as(u8, 8), hal.epaper.ra8_epaper_bits_per_pixel(hal.epaper.pf_8bpp));

    const area: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 64, .height = 4 };
    var n: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_image_bytes(&area, hal.epaper.pf_8bpp, &n));
    try std.testing.expectEqual(@as(usize, 256), n);
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_image_bytes(&area, hal.epaper.pf_4bpp, &n));
    try std.testing.expectEqual(@as(usize, 128), n);
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_image_bytes(&area, hal.epaper.pf_2bpp, &n));
    try std.testing.expectEqual(@as(usize, 64), n);
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_image_bytes(&area, hal.epaper.pf_1bpp, &n));
    try std.testing.expectEqual(@as(usize, 32), n);

    const odd: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 3, .height = 2 };
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_image_bytes(&odd, hal.epaper.pf_4bpp, &n));
    try std.testing.expectEqual(@as(usize, 4), n);

    const empty: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 0, .height = 4 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, hal.epaper.ra8_epaper_image_bytes(&empty, hal.epaper.pf_4bpp, &n));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.epaper.ra8_epaper_image_bytes(null, hal.epaper.pf_4bpp, &n));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.epaper.ra8_epaper_image_bytes(&area, hal.epaper.pf_4bpp, null));
}

test "epaper MC/DC: 1bpp 32px X/width alignment" {
    const ok: hal.epaper.Area = .{ .x = 32, .y = 0, .width = 64, .height = 1 };
    try std.testing.expect(hal.epaper.ra8_epaper_area_is_aligned(&ok, hal.epaper.pf_1bpp));

    const bad_x: hal.epaper.Area = .{ .x = k_epaper_align_unaligned_x, .y = 0, .width = 64, .height = 1 };
    try std.testing.expect(!hal.epaper.ra8_epaper_area_is_aligned(&bad_x, hal.epaper.pf_1bpp));

    const bad_w: hal.epaper.Area = .{ .x = 32, .y = 0, .width = 3, .height = 1 };
    try std.testing.expect(!hal.epaper.ra8_epaper_area_is_aligned(&bad_w, hal.epaper.pf_1bpp));

    try std.testing.expect(hal.epaper.ra8_epaper_area_is_aligned(&bad_x, hal.epaper.pf_4bpp));
    try std.testing.expect(hal.epaper.ra8_epaper_area_is_aligned(&bad_w, hal.epaper.pf_8bpp));
    try std.testing.expect(!hal.epaper.ra8_epaper_area_is_aligned(null, hal.epaper.pf_1bpp));

    var grow: hal.epaper.Area = .{ .x = k_epaper_align_unaligned_x, .y = 0, .width = 3, .height = 1 };
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_align_area(&grow, hal.epaper.pf_1bpp, k_epaper_align_panel_w));
    try std.testing.expectEqual(@as(u16, 0), grow.x);
    try std.testing.expectEqual(@as(u16, 32), grow.width);
    try std.testing.expect(hal.epaper.ra8_epaper_area_is_aligned(&grow, hal.epaper.pf_1bpp));

    var spanning: hal.epaper.Area = .{ .x = k_epaper_align_block_x, .y = 0, .width = k_epaper_align_span_w, .height = 1 };
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_align_area(&spanning, hal.epaper.pf_1bpp, k_epaper_align_panel_w));
    try std.testing.expectEqual(@as(u16, 32), spanning.x);
    try std.testing.expectEqual(@as(u16, 64), spanning.width);

    var noop: hal.epaper.Area = .{ .x = k_epaper_align_unaligned_x, .y = 0, .width = 3, .height = 1 };
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_align_area(&noop, hal.epaper.pf_4bpp, k_epaper_align_panel_w));
    try std.testing.expectEqual(@as(u16, 17), noop.x);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.epaper.ra8_epaper_align_area(null, hal.epaper.pf_1bpp, k_epaper_align_panel_w));
    var any: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 32, .height = 1 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_align_area(&any, hal.epaper.pf_1bpp, 0));
    var outside: hal.epaper.Area = .{ .x = k_epaper_align_past_edge_x, .y = 0, .width = 32, .height = 1 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_align_area(&outside, hal.epaper.pf_1bpp, k_epaper_align_panel_w));
}

test "epaper: waveform modes are LUT-derived, not hardcoded" {
    var wf = std.mem.zeroes(hal.epaper.Waveform);
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_waveform_cfg_for_lut("M641", &wf));
    try std.testing.expectEqual(@as(u8, 0), wf.init);
    try std.testing.expectEqual(@as(u8, 1), wf.du);
    try std.testing.expectEqual(@as(u8, 2), wf.gc16);
    try std.testing.expectEqual(@as(u8, 4), wf.a2);

    wf = std.mem.zeroes(hal.epaper.Waveform);
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_waveform_cfg_for_lut("M641_TFAB1234", &wf));
    try std.testing.expectEqual(@as(u8, 4), wf.a2);

    wf = std.mem.zeroes(hal.epaper.Waveform);
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_waveform_cfg_for_lut("M841", &wf));
    try std.testing.expectEqual(@as(u8, 6), wf.a2);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.epaper.ra8_epaper_waveform_cfg_for_lut(null, &wf));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.epaper.ra8_epaper_waveform_cfg_for_lut("M641", null));
}

test "epaper: init rejects an unset waveform map" {
    try prep();
    var cfg = makeCfg();
    cfg.waveform = std.mem.zeroes(hal.epaper.Waveform);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_init(&cfg));

    cfg = makeCfg();
    cfg.waveform.a2 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_init(&cfg));

    cfg = makeCfg();
    cfg.waveform.a2 = k_epaper_test_bad_wf;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_init(&cfg));
}

test "epaper: VCOM + dev_info refuse before init" {
    try prep();
    var mv: u16 = 0;
    var info = std.mem.zeroes(hal.epaper.DevInfo);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.epaper.ra8_epaper_get_vcom(&mv));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.epaper.ra8_epaper_set_vcom(k_epaper_test_vcom_mv));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.epaper.ra8_epaper_dev_info(&info));
}

test "epaper: VCOM get / set command legs" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));

    var mv: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.epaper.ra8_epaper_get_vcom(null));
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_get_vcom(&mv));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_set_vcom(0));
    try std.testing.expect(!hal.epaper.ra8_epaper_vcom_verified());

    try std.testing.expectEqual(c.k_ra8_err_validation_failed, hal.epaper.ra8_epaper_set_vcom(k_epaper_test_vcom_mv));
    try std.testing.expect(!hal.epaper.ra8_epaper_vcom_verified());

    try grantVcomPermit();

    var info = std.mem.zeroes(hal.epaper.DevInfo);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.epaper.ra8_epaper_dev_info(null));
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_dev_info(&info));
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_sleep());
}

test "epaper: load_image depth sizing + 1bpp alignment refusal" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));

    const bitmap: [k_epaper_bytes_1bpp_8x8]u8 = @splat(0);
    const misaligned: hal.epaper.Area = .{ .x = 8, .y = 0, .width = 64, .height = 1 };
    const aligned: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 64, .height = 1 };
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.epaper.ra8_epaper_load_image(&misaligned, &bitmap, bitmap.len, hal.epaper.pf_1bpp, hal.epaper.endian_little),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.epaper.ra8_epaper_load_image(&aligned, &bitmap, bitmap.len, hal.epaper.pf_1bpp, hal.epaper.endian_little),
    );

    const packed4: [k_epaper_bytes_4bpp_8x8]u8 = @splat(0);
    const packed8: [k_epaper_bytes_8bpp_8x8]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.epaper.ra8_epaper_load_image(&aligned, &packed4, packed4.len, hal.epaper.pf_4bpp, hal.epaper.endian_little),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        hal.epaper.ra8_epaper_load_image(&aligned, &packed8, packed8.len, hal.epaper.pf_4bpp, hal.epaper.endian_little),
    );

    try grantVcomPermit();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_display_area(&aligned, k_epaper_test_bad_wf));
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_sleep());
}
