// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_epaper`.

const std = @import("std");
const err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const ra8_io = @import("ra8_io");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");
const ext_ic = @import("ra8_ext_ic");

const epaper_dimension_over_max: u16 = 0xFFFF;
const epaper_test_pclka_hz: u32 = 100000000;
const epaper_test_baud_hz: u32 = 12000000;
const epaper_test_panel_w: u16 = 800;
const epaper_test_panel_h: u16 = 600;
const epaper_test_buf_pixels: usize = 64;
const epaper_test_vcom_mv: u16 = 1530;
const epaper_test_bad_wf: u8 = 200;
const epaper_test_vcom_loopback: u16 = 0xFFFF;

const epaper_align_panel_w: u16 = 1448;
const epaper_align_unaligned_x: u16 = 17;
const epaper_align_block_x: u16 = 40;
const epaper_align_span_w: u16 = 40;
const epaper_align_past_edge_x: u16 = 1440;

const epaper_bytes_1bpp_8x8: usize = 8;
const epaper_bytes_4bpp_8x8: usize = 32;
const epaper_bytes_8bpp_8x8: usize = 64;

var state_bus: ra8_io.spi_bus_mod.Bus = .{};
var bus_ops: ra8_io.spi_bus_mod.Ops = .{};

fn pinPort(pin: soc.common.Ra8PortPin) soc.common.Ra8Port {
    return @intCast((pin >> 8) & 0xFF);
}

fn pinIndex(pin: soc.common.Ra8PortPin) soc.common.Ra8Pin {
    return @intCast(pin & 0xFF);
}

fn makeCfg() ext_ic.epaper.Cfg {
    return .{
        .bus = .{ .xfer8 = @ptrCast(bus_ops.xfer8), .ctx = bus_ops.ctx },
        .waveform = .{ .init = 0, .du = 1, .gc16 = 2, .a2 = 4 },
        .reset_pin = 0,
        .busy_pin = 0,
        .panel_width = epaper_test_panel_w,
        .panel_height = epaper_test_panel_h,
    };
}

fn prep() !void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = ext_ic.epaper.ra8_epaper_sleep();
    _ = hal.abi.ra8_mstp_init();

    const spi_cfg: hal.spi.Cfg = .{
        .baud_hz = epaper_test_baud_hz,
        .pclka_hz = epaper_test_pclka_hz,
        .mode = 0,
        .lsb_first = false,
        .loopback = false,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_spi_init(0, &spi_cfg));
    try std.testing.expectEqual(err.ok, ra8_io.spi_bus_spi_b.ra8_io_spi_bus_bind_spi_b(@ptrCast(&state_bus), 0));
    try std.testing.expectEqual(err.ok, ra8_io.abi.ra8_io_spi_bus_as_ops(&state_bus, &bus_ops));
}

fn stageSpsrReady() void {
    const both: u32 = @as(u32, soc.spi.ra8_spsr_mask_sptef) | @as(u32, soc.spi.ra8_spsr_mask_sprf);
    for (0..2) |ch| {
        const reg = soc.spi.ra8_spi(@intCast(ch));
        if (reg != null) {
            reg.?.SPSR = both;
        }
    }
}

fn grantVcomPermit() !void {
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_set_vcom(epaper_test_vcom_loopback));
    try std.testing.expect(ext_ic.epaper.ra8_epaper_vcom_verified());
}

test "epaper: init null cfg" {
    try prep();
    try std.testing.expectEqual(err.null_ptr, ext_ic.epaper.ra8_epaper_init(null));
}

test "epaper: init bad cfg" {
    try prep();
    var cfg = makeCfg();

    cfg.bus.xfer8 = null;
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_init(&cfg));
    cfg.bus.xfer8 = bus_ops.xfer8;

    cfg.panel_width = 0;
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_init(&cfg));
    cfg.panel_width = epaper_test_panel_w;

    cfg.panel_height = 0;
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_init(&cfg));
}

test "epaper: calls before init" {
    try prep();
    const area: ext_ic.epaper.Area = .{ .x = 0, .y = 0, .width = 1, .height = 1 };
    const buf: u8 = 0x80;
    try std.testing.expectEqual(
        err.invalid_state,
        ext_ic.epaper.ra8_epaper_load_image(&area, @ptrCast(&buf), 1, ext_ic.epaper.pf_8bpp, ext_ic.epaper.endian_little),
    );
    try std.testing.expectEqual(err.invalid_state, ext_ic.epaper.ra8_epaper_display_area(&area, ext_ic.epaper.wf_gc16));
    try std.testing.expectEqual(err.invalid_state, ext_ic.epaper.ra8_epaper_sleep());
}

test "epaper: happy path" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));
    try std.testing.expectEqual(err.invalid_state, ext_ic.epaper.ra8_epaper_init(&cfg));

    const pixels: [epaper_test_buf_pixels]u8 = @splat(0);
    const area: ext_ic.epaper.Area = .{ .x = 0, .y = 0, .width = 8, .height = 8 };
    try std.testing.expectEqual(
        err.invalid_size,
        ext_ic.epaper.ra8_epaper_load_image(&area, &pixels, 1, ext_ic.epaper.pf_8bpp, ext_ic.epaper.endian_little),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        ext_ic.epaper.ra8_epaper_load_image(null, &pixels, pixels.len, ext_ic.epaper.pf_8bpp, ext_ic.epaper.endian_little),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        ext_ic.epaper.ra8_epaper_load_image(&area, null, pixels.len, ext_ic.epaper.pf_8bpp, ext_ic.epaper.endian_little),
    );

    try std.testing.expectEqual(
        err.ok,
        ext_ic.epaper.ra8_epaper_load_image(&area, &pixels, pixels.len, ext_ic.epaper.pf_8bpp, ext_ic.epaper.endian_little),
    );
    try std.testing.expectEqual(err.validation_failed, ext_ic.epaper.ra8_epaper_display_area(&area, ext_ic.epaper.wf_gc16));
    try grantVcomPermit();
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_satisfy_after(@ptrCast(&state_bus), 2));
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_display_area(&area, ext_ic.epaper.wf_gc16));
    try std.testing.expectEqual(err.null_ptr, ext_ic.epaper.ra8_epaper_display_area(null, ext_ic.epaper.wf_gc16));
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_sleep());

    try std.testing.expectEqual(err.invalid_state, ext_ic.epaper.ra8_epaper_display_area(&area, ext_ic.epaper.wf_gc16));
}

test "epaper display_area LUT poll timeout (real seam poll)" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));

    try grantVcomPermit();
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_wait(@ptrCast(&state_bus)));
    const area: ext_ic.epaper.Area = .{ .x = 0, .y = 0, .width = 8, .height = 8 };
    try std.testing.expectEqual(err.hw_timeout, ext_ic.epaper.ra8_epaper_display_area(&area, ext_ic.epaper.wf_gc16));
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_sleep());
}

test "epaper HRDY wait timeout (real seam poll)" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));

    try grantVcomPermit();
    try std.testing.expectEqual(
        err.ok,
        mocks.ra8_fake_mmio_fail_wait(@ptrCast(&soc.port.ra8_port(pinPort(cfg.busy_pin)).?.PCNTR2)),
    );
    const area: ext_ic.epaper.Area = .{ .x = 0, .y = 0, .width = 8, .height = 8 };
    try std.testing.expectEqual(err.hw_timeout, ext_ic.epaper.ra8_epaper_display_area(&area, ext_ic.epaper.wf_gc16));

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_sleep());
}

test "epaper init pulses /RESET for real on host" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    const port = soc.port.ra8_port(pinPort(cfg.reset_pin)).?;
    const pin_mask: u32 = @as(u32, 1) << @intCast(pinIndex(cfg.reset_pin));

    port.*.PCNTR3 = pin_mask << soc.port.ra8_pcntr_high_half_shift;
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));
    try std.testing.expectEqual(pin_mask, port.*.PCNTR3);
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_sleep());
}

test "epaper MC/DC: validate_cfg 5-cond + load_image 2-cond" {
    try prep();
    stageSpsrReady();
    var cfg = makeCfg();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_sleep());

    cfg = makeCfg();
    cfg.bus.xfer8 = null;
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_init(&cfg));
    cfg = makeCfg();
    cfg.panel_width = 0;
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_init(&cfg));
    cfg = makeCfg();
    cfg.panel_height = 0;
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_init(&cfg));
    cfg = makeCfg();
    cfg.panel_width = epaper_dimension_over_max;
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_init(&cfg));
    cfg = makeCfg();
    cfg.panel_height = epaper_dimension_over_max;
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_init(&cfg));

    try prep();
    stageSpsrReady();
    cfg = makeCfg();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));
    const pixels: [epaper_test_buf_pixels]u8 = @splat(0);
    const area_8x8: ext_ic.epaper.Area = .{ .x = 0, .y = 0, .width = 8, .height = 8 };
    try std.testing.expectEqual(
        err.ok,
        ext_ic.epaper.ra8_epaper_load_image(&area_8x8, &pixels, pixels.len, ext_ic.epaper.pf_8bpp, ext_ic.epaper.endian_little),
    );
    try std.testing.expectEqual(
        err.invalid_size,
        ext_ic.epaper.ra8_epaper_load_image(&area_8x8, &pixels, 1, ext_ic.epaper.pf_8bpp, ext_ic.epaper.endian_little),
    );
    const area_0x0: ext_ic.epaper.Area = .{ .x = 0, .y = 0, .width = 0, .height = 0 };
    try std.testing.expectEqual(
        err.invalid_size,
        ext_ic.epaper.ra8_epaper_load_image(&area_0x0, &pixels, 0, ext_ic.epaper.pf_8bpp, ext_ic.epaper.endian_little),
    );
    _ = ext_ic.epaper.ra8_epaper_sleep();
}

test "epaper: bits_per_pixel + image_bytes" {
    try std.testing.expectEqual(@as(u8, 1), ext_ic.epaper.ra8_epaper_bits_per_pixel(ext_ic.epaper.pf_1bpp));
    try std.testing.expectEqual(@as(u8, 2), ext_ic.epaper.ra8_epaper_bits_per_pixel(ext_ic.epaper.pf_2bpp));
    try std.testing.expectEqual(@as(u8, 4), ext_ic.epaper.ra8_epaper_bits_per_pixel(ext_ic.epaper.pf_4bpp));
    try std.testing.expectEqual(@as(u8, 8), ext_ic.epaper.ra8_epaper_bits_per_pixel(ext_ic.epaper.pf_8bpp));

    const area: ext_ic.epaper.Area = .{ .x = 0, .y = 0, .width = 64, .height = 4 };
    var n: usize = 0;
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_image_bytes(&area, ext_ic.epaper.pf_8bpp, &n));
    try std.testing.expectEqual(@as(usize, 256), n);
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_image_bytes(&area, ext_ic.epaper.pf_4bpp, &n));
    try std.testing.expectEqual(@as(usize, 128), n);
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_image_bytes(&area, ext_ic.epaper.pf_2bpp, &n));
    try std.testing.expectEqual(@as(usize, 64), n);
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_image_bytes(&area, ext_ic.epaper.pf_1bpp, &n));
    try std.testing.expectEqual(@as(usize, 32), n);

    const odd: ext_ic.epaper.Area = .{ .x = 0, .y = 0, .width = 3, .height = 2 };
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_image_bytes(&odd, ext_ic.epaper.pf_4bpp, &n));
    try std.testing.expectEqual(@as(usize, 4), n);

    const empty: ext_ic.epaper.Area = .{ .x = 0, .y = 0, .width = 0, .height = 4 };
    try std.testing.expectEqual(err.invalid_size, ext_ic.epaper.ra8_epaper_image_bytes(&empty, ext_ic.epaper.pf_4bpp, &n));
    try std.testing.expectEqual(err.null_ptr, ext_ic.epaper.ra8_epaper_image_bytes(null, ext_ic.epaper.pf_4bpp, &n));
    try std.testing.expectEqual(err.null_ptr, ext_ic.epaper.ra8_epaper_image_bytes(&area, ext_ic.epaper.pf_4bpp, null));
}

test "epaper MC/DC: 1bpp 32px X/width alignment" {
    const ok: ext_ic.epaper.Area = .{ .x = 32, .y = 0, .width = 64, .height = 1 };
    try std.testing.expect(ext_ic.epaper.ra8_epaper_area_is_aligned(&ok, ext_ic.epaper.pf_1bpp));

    const bad_x: ext_ic.epaper.Area = .{ .x = epaper_align_unaligned_x, .y = 0, .width = 64, .height = 1 };
    try std.testing.expect(!ext_ic.epaper.ra8_epaper_area_is_aligned(&bad_x, ext_ic.epaper.pf_1bpp));

    const bad_w: ext_ic.epaper.Area = .{ .x = 32, .y = 0, .width = 3, .height = 1 };
    try std.testing.expect(!ext_ic.epaper.ra8_epaper_area_is_aligned(&bad_w, ext_ic.epaper.pf_1bpp));

    try std.testing.expect(ext_ic.epaper.ra8_epaper_area_is_aligned(&bad_x, ext_ic.epaper.pf_4bpp));
    try std.testing.expect(ext_ic.epaper.ra8_epaper_area_is_aligned(&bad_w, ext_ic.epaper.pf_8bpp));
    try std.testing.expect(!ext_ic.epaper.ra8_epaper_area_is_aligned(null, ext_ic.epaper.pf_1bpp));

    var grow: ext_ic.epaper.Area = .{ .x = epaper_align_unaligned_x, .y = 0, .width = 3, .height = 1 };
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_align_area(&grow, ext_ic.epaper.pf_1bpp, epaper_align_panel_w));
    try std.testing.expectEqual(@as(u16, 0), grow.x);
    try std.testing.expectEqual(@as(u16, 32), grow.width);
    try std.testing.expect(ext_ic.epaper.ra8_epaper_area_is_aligned(&grow, ext_ic.epaper.pf_1bpp));

    var spanning: ext_ic.epaper.Area = .{ .x = epaper_align_block_x, .y = 0, .width = epaper_align_span_w, .height = 1 };
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_align_area(&spanning, ext_ic.epaper.pf_1bpp, epaper_align_panel_w));
    try std.testing.expectEqual(@as(u16, 32), spanning.x);
    try std.testing.expectEqual(@as(u16, 64), spanning.width);

    var noop: ext_ic.epaper.Area = .{ .x = epaper_align_unaligned_x, .y = 0, .width = 3, .height = 1 };
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_align_area(&noop, ext_ic.epaper.pf_4bpp, epaper_align_panel_w));
    try std.testing.expectEqual(@as(u16, 17), noop.x);

    try std.testing.expectEqual(err.null_ptr, ext_ic.epaper.ra8_epaper_align_area(null, ext_ic.epaper.pf_1bpp, epaper_align_panel_w));
    var any: ext_ic.epaper.Area = .{ .x = 0, .y = 0, .width = 32, .height = 1 };
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_align_area(&any, ext_ic.epaper.pf_1bpp, 0));
    var outside: ext_ic.epaper.Area = .{ .x = epaper_align_past_edge_x, .y = 0, .width = 32, .height = 1 };
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_align_area(&outside, ext_ic.epaper.pf_1bpp, epaper_align_panel_w));
}

test "epaper: waveform modes are LUT-derived, not hardcoded" {
    var wf: ext_ic.epaper.Waveform = .{ .init = 0, .du = 0, .gc16 = 0, .a2 = 0 };
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_waveform_cfg_for_lut("M641", &wf));
    try std.testing.expectEqual(@as(u8, 0), wf.init);
    try std.testing.expectEqual(@as(u8, 1), wf.du);
    try std.testing.expectEqual(@as(u8, 2), wf.gc16);
    try std.testing.expectEqual(@as(u8, 4), wf.a2);

    wf = .{ .init = 0, .du = 0, .gc16 = 0, .a2 = 0 };
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_waveform_cfg_for_lut("M641_TFAB1234", &wf));
    try std.testing.expectEqual(@as(u8, 4), wf.a2);

    wf = .{ .init = 0, .du = 0, .gc16 = 0, .a2 = 0 };
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_waveform_cfg_for_lut("M841", &wf));
    try std.testing.expectEqual(@as(u8, 6), wf.a2);

    try std.testing.expectEqual(err.null_ptr, ext_ic.epaper.ra8_epaper_waveform_cfg_for_lut(null, &wf));
    try std.testing.expectEqual(err.null_ptr, ext_ic.epaper.ra8_epaper_waveform_cfg_for_lut("M641", null));
}

test "epaper: init rejects an unset waveform map" {
    try prep();
    var cfg = makeCfg();
    cfg.waveform = .{ .init = 0, .du = 0, .gc16 = 0, .a2 = 0 };
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_init(&cfg));

    cfg = makeCfg();
    cfg.waveform.a2 = 0;
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_init(&cfg));

    cfg = makeCfg();
    cfg.waveform.a2 = epaper_test_bad_wf;
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_init(&cfg));
}

test "epaper: VCOM + dev_info refuse before init" {
    try prep();
    var mv: u16 = 0;
    var info: ext_ic.epaper.DevInfo = .{};
    try std.testing.expectEqual(err.invalid_state, ext_ic.epaper.ra8_epaper_get_vcom(&mv));
    try std.testing.expectEqual(err.invalid_state, ext_ic.epaper.ra8_epaper_set_vcom(epaper_test_vcom_mv));
    try std.testing.expectEqual(err.invalid_state, ext_ic.epaper.ra8_epaper_dev_info(&info));
}

test "epaper: VCOM get / set command legs" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));

    var mv: u16 = 0;
    try std.testing.expectEqual(err.null_ptr, ext_ic.epaper.ra8_epaper_get_vcom(null));
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_get_vcom(&mv));
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_set_vcom(0));
    try std.testing.expect(!ext_ic.epaper.ra8_epaper_vcom_verified());

    try std.testing.expectEqual(err.validation_failed, ext_ic.epaper.ra8_epaper_set_vcom(epaper_test_vcom_mv));
    try std.testing.expect(!ext_ic.epaper.ra8_epaper_vcom_verified());

    try grantVcomPermit();

    var info: ext_ic.epaper.DevInfo = .{};
    try std.testing.expectEqual(err.null_ptr, ext_ic.epaper.ra8_epaper_dev_info(null));
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_dev_info(&info));
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_sleep());
}

test "epaper: load_image depth sizing + 1bpp alignment refusal" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));

    const bitmap: [epaper_bytes_1bpp_8x8]u8 = @splat(0);
    const misaligned: ext_ic.epaper.Area = .{ .x = 8, .y = 0, .width = 64, .height = 1 };
    const aligned: ext_ic.epaper.Area = .{ .x = 0, .y = 0, .width = 64, .height = 1 };
    try std.testing.expectEqual(
        err.invalid_arg,
        ext_ic.epaper.ra8_epaper_load_image(&misaligned, &bitmap, bitmap.len, ext_ic.epaper.pf_1bpp, ext_ic.epaper.endian_little),
    );
    try std.testing.expectEqual(
        err.ok,
        ext_ic.epaper.ra8_epaper_load_image(&aligned, &bitmap, bitmap.len, ext_ic.epaper.pf_1bpp, ext_ic.epaper.endian_little),
    );

    const packed4: [epaper_bytes_4bpp_8x8]u8 = @splat(0);
    const packed8: [epaper_bytes_8bpp_8x8]u8 = @splat(0);
    try std.testing.expectEqual(
        err.ok,
        ext_ic.epaper.ra8_epaper_load_image(&aligned, &packed4, packed4.len, ext_ic.epaper.pf_4bpp, ext_ic.epaper.endian_little),
    );
    try std.testing.expectEqual(
        err.invalid_size,
        ext_ic.epaper.ra8_epaper_load_image(&aligned, &packed8, packed8.len, ext_ic.epaper.pf_4bpp, ext_ic.epaper.endian_little),
    );

    try grantVcomPermit();
    try std.testing.expectEqual(err.invalid_arg, ext_ic.epaper.ra8_epaper_display_area(&aligned, epaper_test_bad_wf));
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_sleep());
}
