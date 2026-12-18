// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_ceu_capture.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");

const k_ceu_out_height: u16 = 240;
const k_ceu_h_scale_unity: u16 = 0x800;
const k_ceu_out_width: u16 = 320;
const k_ceu_image_area_bytes: u32 = 4096;
const k_ceu_v_scale_half: u16 = 0x400;

const k_ceu_probe_cfwcr_b: u32 = 0xCAFEBABE;
const k_ceu_probe_cfwcr_a: u32 = 0xDEADBEEF;

const k_test_ceu_width: u16 = 1280;
const k_test_ceu_height: u16 = 720;
const k_test_ceu_stride: u16 = 2560;
const k_test_ceu_ints: u32 = soc.ceu.k_ra8_ceu_evt_cpe | soc.ceu.k_ra8_ceu_evt_vd;

const k_test_ceu_buffer_addr: usize = 0x68000040;
const k_test_ceu_buffer_b: usize = 0x68001000;
const k_test_ceu_buffer_c: usize = 0x68002000;
const k_test_ceu_buffer_d: usize = 0x68003000;
const k_test_ceu_unaligned: usize = 0x68000043;
const k_test_ceu_dma_src: usize = 0x68010000;
const k_test_ceu_dma_dst: usize = 0x68020000;
const k_test_ceu_dma_bytes: u32 = 2048;

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_ceu_attach_handler(null, null);
}

fn makeCfg() c.ra8_ceu_config_t {
    var cfg = std.mem.zeroes(c.ra8_ceu_config_t);
    cfg.width_px = k_test_ceu_width;
    cfg.height_px = k_test_ceu_height;
    cfg.x_capture_px = k_test_ceu_width;
    cfg.y_capture_lines = k_test_ceu_height;
    cfg.dst_stride = k_test_ceu_stride;
    cfg.bytes_per_pixel = 2;
    cfg.interrupts = k_test_ceu_ints;
    cfg.capture_format = c.k_ra8_ceu_fmt_image_capture;
    cfg.capture_mode = c.k_ra8_ceu_capture_single;
    cfg.data_bus = c.k_ra8_ceu_bus_8_bit;
    cfg.hsync_polarity = c.k_ra8_ceu_pol_high_active;
    cfg.vsync_polarity = c.k_ra8_ceu_pol_high_active;
    cfg.field_polarity = c.k_ra8_ceu_pol_high_active;
    cfg.input_order = c.k_ra8_ceu_input_cb0_y0_cr0_y1;
    cfg.output_format = c.k_ra8_ceu_output_ycbcr_422;
    cfg.burst_mode = c.k_ra8_ceu_burst_64;
    cfg.first_field = c.k_ra8_ceu_field_immediate;
    cfg.edge = .{
        .data = c.k_ra8_ceu_edge_rising,
        .hsync = c.k_ra8_ceu_edge_rising,
        .vsync = c.k_ra8_ceu_edge_rising,
        .field = c.k_ra8_ceu_edge_rising,
    };
    return cfg;
}

test "ceu init happy" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));

    try std.testing.expectEqual(@as(u32, k_test_ceu_stride), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdwdr).*);
    const cmcyr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cmcyr).*;
    try std.testing.expectEqual(@as(u32, k_test_ceu_width), cmcyr & 0xFFFF);
    try std.testing.expectEqual(@as(u32, k_test_ceu_height), cmcyr >> 16);
    try std.testing.expectEqual(k_test_ceu_ints, soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_ceier).*);
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cflcr).*);
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cfwcr).*);
    try std.testing.expect((soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdocr).* & soc.ceu.k_ra8_ceu_cdocr_mask_cds) != 0);
}

test "ceu init null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ceu_init(null));
}

test "ceu init continuous-only-image rule" {
    prep();
    var cfg = makeCfg();
    cfg.capture_mode = c.k_ra8_ceu_capture_continuous;
    cfg.capture_format = c.k_ra8_ceu_fmt_data_synchronous;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ceu_init(&cfg));
}

test "ceu init data-enable format" {
    prep();
    var cfg = makeCfg();
    cfg.capture_format = c.k_ra8_ceu_fmt_data_enable;
    cfg.image_area_size = k_ceu_image_area_bytes;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));

    const camcr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_camcr).*;
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_ceu_fmt_data_enable),
        (camcr & soc.ceu.k_ra8_ceu_camcr_mask_jpg) >> soc.ceu.k_ra8_ceu_camcr_shift_jpg,
    );
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cmcyr).*);
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_camor).*);
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capwr).*);
}

test "ceu init continuous mode" {
    prep();
    var cfg = makeCfg();
    cfg.capture_mode = c.k_ra8_ceu_capture_continuous;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    const capcr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capcr).*;
    try std.testing.expect((capcr & soc.ceu.k_ra8_ceu_capcr_mask_ctncp) != 0);
}

test "ceu init interlace one-field" {
    prep();
    var cfg = makeCfg();
    cfg.interlace = true;
    cfg.one_field_only = true;
    cfg.first_field = c.k_ra8_ceu_field_top;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    const caifr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_caifr).*;
    try std.testing.expect((caifr & soc.ceu.k_ra8_ceu_caifr_mask_ifs) != 0);
    try std.testing.expect((caifr & soc.ceu.k_ra8_ceu_caifr_mask_cim) != 0);
    try std.testing.expectEqual(@as(u32, c.k_ra8_ceu_field_top), caifr & soc.ceu.k_ra8_ceu_caifr_mask_fci);
}

test "ceu init byte swap all" {
    prep();
    var cfg = makeCfg();
    cfg.byte_swap.swap_8_bit = true;
    cfg.byte_swap.swap_16_bit = true;
    cfg.byte_swap.swap_32_bit = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    const cdocr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdocr).*;
    try std.testing.expect((cdocr & soc.ceu.k_ra8_ceu_cdocr_mask_cobs) != 0);
    try std.testing.expect((cdocr & soc.ceu.k_ra8_ceu_cdocr_mask_cows) != 0);
    try std.testing.expect((cdocr & soc.ceu.k_ra8_ceu_cdocr_mask_cols) != 0);
}

test "ceu init scale-down + clip" {
    prep();
    var cfg = makeCfg();
    cfg.scale.h_mantissa = 2;
    cfg.scale.h_fraction = k_ceu_h_scale_unity;
    cfg.scale.v_mantissa = 1;
    cfg.scale.v_fraction = k_ceu_v_scale_half;
    cfg.scale.h_output_clip = k_ceu_out_width;
    cfg.scale.v_output_clip = k_ceu_out_height;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    const cflcr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cflcr).*;
    try std.testing.expect((cflcr & soc.ceu.k_ra8_ceu_cflcr_mask_hmant) != 0);
    try std.testing.expect((cflcr & soc.ceu.k_ra8_ceu_cflcr_mask_vmant) != 0);
    const cfszr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cfszr).*;
    try std.testing.expectEqual(@as(u32, 320), cfszr & soc.ceu.k_ra8_ceu_cfszr_mask_hfclp);
}

test "ceu init LPF + burst + frame-drop" {
    prep();
    var cfg = makeCfg();
    cfg.low_pass_filter = true;
    cfg.burst_mode = c.k_ra8_ceu_burst_256;
    cfg.frame_drop = 4;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expect((soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_clfcr).* & soc.ceu.k_ra8_ceu_clfcr_mask_lpf) != 0);
    const capcr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capcr).*;
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_ceu_burst_256),
        (capcr & soc.ceu.k_ra8_ceu_capcr_mask_mtcm) >> soc.ceu.k_ra8_ceu_capcr_shift_mtcm,
    );
    try std.testing.expectEqual(
        @as(u32, 4),
        (capcr & soc.ceu.k_ra8_ceu_capcr_mask_fdrp) >> soc.ceu.k_ra8_ceu_capcr_shift_fdrp,
    );
}

test "ceu capture_start happy" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_capture_arm(@ptrFromInt(k_test_ceu_buffer_addr)));
    try std.testing.expectEqual(@as(u32, k_test_ceu_buffer_addr), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdayr).*);
    try std.testing.expectEqual(@as(u32, k_test_ceu_buffer_addr), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdacr).*);
    const capsr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capsr).*;
    try std.testing.expect((capsr & soc.ceu.k_ra8_ceu_capsr_mask_ce) != 0);
}

test "ceu capture_start null buffer" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ceu_capture_arm(null));
}

test "ceu capture_start unaligned" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ceu_capture_arm(@ptrFromInt(k_test_ceu_unaligned)));
}

test "ceu capture_start busy" {
    prep();
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cstsr).* = soc.ceu.k_ra8_ceu_cstsr_mask_cpton;
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_ceu_capture_arm(@ptrFromInt(k_test_ceu_buffer_addr)));

    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cstsr).* = 0;
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capsr).* = soc.ceu.k_ra8_ceu_capsr_mask_cpkil;
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_ceu_capture_arm(@ptrFromInt(k_test_ceu_buffer_addr)));
}

test "ceu capture_start_ex full bundle" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));

    var bufs = std.mem.zeroes(c.ra8_ceu_buffers_t);
    bufs.y_top = @ptrFromInt(k_test_ceu_buffer_addr);
    bufs.c_top = @ptrFromInt(k_test_ceu_buffer_b);
    bufs.y_bottom = @ptrFromInt(k_test_ceu_buffer_c);
    bufs.c_bottom = @ptrFromInt(k_test_ceu_buffer_d);
    bufs.bundle_size_bytes = 1024;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_capture_start_ex(&bufs));

    try std.testing.expectEqual(@as(u32, k_test_ceu_buffer_addr), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdayr).*);
    try std.testing.expectEqual(@as(u32, k_test_ceu_buffer_b), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdacr).*);
    try std.testing.expectEqual(@as(u32, k_test_ceu_buffer_c), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdbyr).*);
    try std.testing.expectEqual(@as(u32, k_test_ceu_buffer_d), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdbcr).*);
    try std.testing.expectEqual(@as(u32, 1024), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cbdsr).*);
}

test "ceu capture_start_ex misaligned" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    var bufs = std.mem.zeroes(c.ra8_ceu_buffers_t);
    bufs.y_top = @ptrFromInt(k_test_ceu_buffer_addr);
    bufs.c_top = @ptrFromInt(k_test_ceu_unaligned);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ceu_capture_start_ex(&bufs));
}

test "ceu capture_start_ex null" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ceu_capture_start_ex(null));
}

test "ceu capture_disarm" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_capture_arm(@ptrFromInt(k_test_ceu_buffer_addr)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_capture_disarm());
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capsr).* & soc.ceu.k_ra8_ceu_capsr_mask_ce);
}

test "ceu data-enable arms firewall" {
    prep();
    var cfg = makeCfg();
    cfg.capture_format = c.k_ra8_ceu_fmt_data_enable;
    cfg.image_area_size = k_ceu_image_area_bytes;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_capture_arm(@ptrFromInt(k_test_ceu_buffer_addr)));
    const cfwcr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cfwcr).*;
    try std.testing.expect((cfwcr & soc.ceu.k_ra8_ceu_cfwcr_mask_fwe) != 0);
}

test "ceu dma_pump" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ceu_dma_pump(0, @ptrFromInt(k_test_ceu_dma_src), @ptrFromInt(k_test_ceu_dma_dst), k_test_ceu_dma_bytes),
    );
}

test "ceu dma_pump bad args" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ceu_dma_pump(0, null, @ptrFromInt(k_test_ceu_dma_dst), 64));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ceu_dma_pump(0, @ptrFromInt(k_test_ceu_dma_src), null, 64));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ceu_dma_pump(0, @ptrFromInt(k_test_ceu_dma_src), @ptrFromInt(k_test_ceu_dma_dst), 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ceu_dma_pump(0, @ptrFromInt(k_test_ceu_dma_src), @ptrFromInt(k_test_ceu_dma_dst), 7),
    );
}

test "ceu set_dma_buffer happy" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_set_dma_buffer(@ptrFromInt(k_test_ceu_buffer_addr), k_test_ceu_dma_bytes));
}

test "ceu set_dma_buffer null" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ceu_set_dma_buffer(null, k_test_ceu_dma_bytes));
}

test "ceu set_dma_buffer zero len" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ceu_set_dma_buffer(@ptrFromInt(k_test_ceu_buffer_addr), 0));
}

test "ceu set_dma_buffer misaligned" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ceu_set_dma_buffer(@ptrFromInt(k_test_ceu_unaligned), k_test_ceu_dma_bytes),
    );
}

test "ceu capture_start single (num_frames=1)" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_set_dma_buffer(@ptrFromInt(k_test_ceu_buffer_addr), k_test_ceu_dma_bytes));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_capture_start(1));
    const capcr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capcr).*;
    try std.testing.expectEqual(@as(u32, 0), capcr & (@as(u32, 1) << soc.ceu.k_ra8_ceu_capcr_shift_ctncp));
    const capsr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capsr).*;
    try std.testing.expect((capsr & soc.ceu.k_ra8_ceu_capsr_mask_ce) != 0);
}

test "ceu capture_start continuous (num_frames=0)" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_set_dma_buffer(@ptrFromInt(k_test_ceu_buffer_addr), k_test_ceu_dma_bytes));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_capture_start(0));
    const capcr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capcr).*;
    try std.testing.expect((capcr & (@as(u32, 1) << soc.ceu.k_ra8_ceu_capcr_shift_ctncp)) != 0);
}

test "ceu capture_start without set_dma_buffer" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_deinit());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_ceu_capture_start(1));
}

test "ceu capture_stop wrapper" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_set_dma_buffer(@ptrFromInt(k_test_ceu_buffer_addr), k_test_ceu_dma_bytes));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_capture_start(1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_capture_stop());
    const capsr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capsr).*;
    try std.testing.expectEqual(@as(u32, 0), capsr & soc.ceu.k_ra8_ceu_capsr_mask_ce);
}

test "ceu deinit" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_deinit());
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_ceier).*);
    const capsr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capsr).*;
    try std.testing.expect((capsr & soc.ceu.k_ra8_ceu_capsr_mask_cpkil) != 0);
}

test "ceu init MC/DC: continuous && format!=image" {
    prep();
    var v1 = makeCfg();
    v1.capture_mode = c.k_ra8_ceu_capture_single;
    v1.capture_format = c.k_ra8_ceu_fmt_data_synchronous;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&v1));

    prep();
    var v2 = makeCfg();
    v2.capture_mode = c.k_ra8_ceu_capture_continuous;
    v2.capture_format = c.k_ra8_ceu_fmt_image_capture;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&v2));

    prep();
    var v3 = makeCfg();
    v3.capture_mode = c.k_ra8_ceu_capture_continuous;
    v3.capture_format = c.k_ra8_ceu_fmt_data_synchronous;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ceu_init(&v3));
}

test "ceu arm MC/DC: image_area!=0 && y_top!=NULL" {
    prep();
    var cfg = makeCfg();
    cfg.capture_format = c.k_ra8_ceu_fmt_data_enable;
    cfg.image_area_size = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cfwcr).* = k_ceu_probe_cfwcr_a;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_capture_arm(@ptrFromInt(k_test_ceu_buffer_addr)));
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cfwcr).*);

    prep();
    cfg = makeCfg();
    cfg.capture_format = c.k_ra8_ceu_fmt_data_enable;
    cfg.image_area_size = k_ceu_image_area_bytes;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    const bufs_v2 = std.mem.zeroes(c.ra8_ceu_buffers_t);
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cfwcr).* = k_ceu_probe_cfwcr_b;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ceu_capture_start_ex(&bufs_v2));
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cfwcr).*);

    prep();
    cfg = makeCfg();
    cfg.capture_format = c.k_ra8_ceu_fmt_data_enable;
    cfg.image_area_size = k_ceu_image_area_bytes;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cfwcr).* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_capture_arm(@ptrFromInt(k_test_ceu_buffer_addr)));
    try std.testing.expect((soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cfwcr).* & soc.ceu.k_ra8_ceu_cfwcr_mask_fwe) != 0);
}
