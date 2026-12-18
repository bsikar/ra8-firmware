// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_ceu_config.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const fw_core = @import("fw_core");
const soc = @import("soc_ra8");

const k_ceu_probe_cdssr_small: u32 = 0x200;
const k_ceu_probe_cdssr_wide: u32 = 0xCAFE0000;

const k_test_ceu_width: u16 = 1280;
const k_test_ceu_height: u16 = 720;
const k_test_ceu_stride: u16 = 2560;
const k_test_ceu_clip_width: u16 = 640;
const k_test_ceu_ints: u32 = soc.ceu.k_ra8_ceu_evt_cpe | soc.ceu.k_ra8_ceu_evt_vd;

const k_test_ceu_buffer_addr: usize = 0x68000040;
const k_test_ceu_buffer_b: usize = 0x68001000;
const k_test_ceu_buffer_c: usize = 0x68002000;
const k_test_ceu_unaligned: usize = 0x68000043;

const k_board_cam_sw46_mask: u8 = 0x20;
const k_board_cam_gpt_channel: u8 = 12;
const k_board_cam_xclk_div: u32 = 4;

var s_ceu_cb_count: u32 = 0;
var s_ceu_cb_last_mask: u32 = 0;
var s_ceu_cb_last_ctx: ?*anyopaque = null;

fn stubCeuCb(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    s_ceu_cb_count += 1;
    s_ceu_cb_last_mask = mask;
    s_ceu_cb_last_ctx = ctx;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
    s_ceu_cb_count = 0;
    s_ceu_cb_last_mask = 0;
    s_ceu_cb_last_ctx = null;
    _ = c.ra8_ceu_attach_handler(null, null);
}

fn internalBoardCamPrep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_mstp_init();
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

test "ceu status get + clear" {
    prep();
    const seed: u32 = soc.ceu.k_ra8_ceu_evt_cpe | soc.ceu.k_ra8_ceu_evt_vd;
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cetcr).* = seed;

    var snapshot: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_get_status(&snapshot));
    try std.testing.expectEqual(seed, snapshot);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_clear_status(soc.ceu.k_ra8_ceu_evt_cpe));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_get_status(&snapshot));
    try std.testing.expectEqual(@as(u32, soc.ceu.k_ra8_ceu_evt_vd), snapshot);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ceu_get_status(null));
}

test "ceu status_snapshot" {
    prep();
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cetcr).* = soc.ceu.k_ra8_ceu_evt_cpe;
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cstsr).* = soc.ceu.k_ra8_ceu_cstsr_mask_cpton | soc.ceu.k_ra8_ceu_cstsr_mask_cpfld;
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdssr).* = k_ceu_probe_cdssr_small;

    var st = std.mem.zeroes(c.ra8_ceu_status_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_status_snapshot(&st));
    try std.testing.expect(st.capturing);
    try std.testing.expect(st.top_field);
    try std.testing.expectEqual(@as(u32, 0x200), st.data_size);
    try std.testing.expectEqual(@as(u32, soc.ceu.k_ra8_ceu_evt_cpe), st.events);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ceu_status_snapshot(null));
}

test "ceu data_size_get" {
    prep();
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdssr).* = k_ceu_probe_cdssr_wide;
    var bytes: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_data_size_get(&bytes));
    try std.testing.expectEqual(@as(u32, 0xCAFE0000), bytes);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ceu_data_size_get(null));
}

test "ceu interrupts_set" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_interrupts_set(soc.ceu.k_ra8_ceu_evt_mask_all_errors));
    try std.testing.expectEqual(@as(u32, soc.ceu.k_ra8_ceu_evt_mask_all_errors), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_ceier).*);
}

test "ceu attach + dispatch" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));

    const cookie: ?*anyopaque = @ptrFromInt(0xDEADBEEF);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_attach_handler(stubCeuCb, cookie));

    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cetcr).* =
        soc.ceu.k_ra8_ceu_evt_cpe | soc.ceu.k_ra8_ceu_evt_vd | soc.ceu.k_ra8_ceu_evt_firewall;
    c.ra8_ceu_dispatch();

    try std.testing.expectEqual(@as(u32, 1), s_ceu_cb_count);
    try std.testing.expectEqual(cookie, s_ceu_cb_last_ctx);
    try std.testing.expectEqual(@as(u32, soc.ceu.k_ra8_ceu_evt_cpe | soc.ceu.k_ra8_ceu_evt_vd), s_ceu_cb_last_mask);

    var cetcr_after: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_get_status(&cetcr_after));
    try std.testing.expectEqual(@as(u32, 0), cetcr_after);
}

test "ceu dispatch no handler" {
    prep();
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cetcr).* = soc.ceu.k_ra8_ceu_evt_cpe;
    c.ra8_ceu_dispatch();
    try std.testing.expectEqual(@as(u32, 0), s_ceu_cb_count);
}

test "ceu power transition" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_enter_stop());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_exit_stop());
    const capsr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capsr).*;
    try std.testing.expect((capsr & soc.ceu.k_ra8_ceu_capsr_mask_cpkil) != 0);
}

test "ceu reset" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_reset());
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cstsr).* & soc.ceu.k_ra8_ceu_cstsr_mask_cpton);
}

test "ceu wait_idle timeout + MC/DC vectors" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cstsr).* = soc.ceu.k_ra8_ceu_cstsr_mask_cpton;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cstsr)));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_ceu_reset());
    c.ra8_fake_mmio_reset();

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cstsr)));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_ceu_reset());
    c.ra8_fake_mmio_reset();

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cstsr), 2));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_reset());
    c.ra8_fake_mmio_reset();

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cstsr)));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_ceu_init(&cfg));
}

test "ceu plane_b_program" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    soc.ceu.ra8_ceu_reg32_plane(soc.ceu.k_ra8_ceu_off_cdayr, soc.ceu.k_ra8_ceu_plane_a_off).* = k_test_ceu_buffer_addr;
    var bufs = std.mem.zeroes(c.ra8_ceu_buffers_t);
    bufs.y_top = @ptrFromInt(k_test_ceu_buffer_b);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_plane_b_program(&bufs));
    try std.testing.expectEqual(
        @as(u32, k_test_ceu_buffer_b),
        soc.ceu.ra8_ceu_reg32_plane(soc.ceu.k_ra8_ceu_off_cdayr, soc.ceu.k_ra8_ceu_plane_b_off).*,
    );
    const crcntr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_crcntr).*;
    try std.testing.expect((crcntr & soc.ceu.k_ra8_ceu_crcntr_mask_rvs) != 0);
}

test "ceu plane_b misaligned" {
    prep();
    var bufs = std.mem.zeroes(c.ra8_ceu_buffers_t);
    bufs.y_top = @ptrFromInt(k_test_ceu_unaligned);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ceu_plane_b_program(&bufs));
}

test "ceu plane_b null mirror" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    soc.ceu.ra8_ceu_reg32_plane(soc.ceu.k_ra8_ceu_off_cdayr, soc.ceu.k_ra8_ceu_plane_a_off).* = k_test_ceu_buffer_c;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_plane_b_program(null));
    try std.testing.expectEqual(
        @as(u32, k_test_ceu_buffer_c),
        soc.ceu.ra8_ceu_reg32_plane(soc.ceu.k_ra8_ceu_off_cdayr, soc.ceu.k_ra8_ceu_plane_b_off).*,
    );
}

test "ceu plane_swap_force" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_plane_swap_force());
    try std.testing.expect((soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_crcmpr).* & soc.ceu.k_ra8_ceu_crcmpr_mask_ra) != 0);
}

test "ceu firewall_set" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_firewall_set(true, 0x68001FFF));
    const cfwcr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cfwcr).*;
    try std.testing.expect((cfwcr & soc.ceu.k_ra8_ceu_cfwcr_mask_fwe) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_firewall_set(false, 0));
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cfwcr).*);
}

test "ceu byte_swap_set" {
    prep();
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdocr).* = soc.ceu.k_ra8_ceu_cdocr_mask_cds;
    const sw: c.ra8_ceu_byte_swap_t = .{
        .swap_8_bit = true,
        .swap_16_bit = false,
        .swap_32_bit = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_byte_swap_set(&sw));
    const cdocr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdocr).*;
    try std.testing.expect((cdocr & soc.ceu.k_ra8_ceu_cdocr_mask_cobs) != 0);
    try std.testing.expectEqual(@as(u32, 0), cdocr & soc.ceu.k_ra8_ceu_cdocr_mask_cows);
    try std.testing.expect((cdocr & soc.ceu.k_ra8_ceu_cdocr_mask_cols) != 0);
    try std.testing.expect((cdocr & soc.ceu.k_ra8_ceu_cdocr_mask_cds) != 0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ceu_byte_swap_set(null));
}

test "ceu bundle_size_set" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_bundle_size_set(0x1234));
    try std.testing.expectEqual(@as(u32, 0x1230), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cbdsr).*);
}

test "ceu low_pass_set" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_low_pass_set(true));
    try std.testing.expect((soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_clfcr).* & soc.ceu.k_ra8_ceu_clfcr_mask_lpf) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_low_pass_set(false));
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_clfcr).*);
}

test "ceu capture_mode_set" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_capture_mode_set(c.k_ra8_ceu_capture_continuous));
    try std.testing.expect((soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capcr).* & soc.ceu.k_ra8_ceu_capcr_mask_ctncp) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_capture_mode_set(c.k_ra8_ceu_capture_single));
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capcr).* & soc.ceu.k_ra8_ceu_capcr_mask_ctncp);
}

test "ceu frame_drop_set" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_frame_drop_set(7));
    const fdrp_val = (soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capcr).* & soc.ceu.k_ra8_ceu_capcr_mask_fdrp) >> soc.ceu.k_ra8_ceu_capcr_shift_fdrp;
    try std.testing.expectEqual(@as(u32, 7), fdrp_val);
}

test "ceu: destination stride derivation" {
    prep();
    var cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(@as(u32, k_test_ceu_stride), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdwdr).*);

    prep();
    cfg = makeCfg();
    cfg.dst_stride = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(@as(u32, k_test_ceu_width) * 2, soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdwdr).*);

    prep();
    cfg = makeCfg();
    cfg.dst_stride = 0;
    cfg.scale.h_output_clip = k_test_ceu_clip_width;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(@as(u32, k_test_ceu_clip_width) * 2, soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdwdr).*);

    prep();
    cfg = makeCfg();
    cfg.dst_stride = 0;
    cfg.bytes_per_pixel = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdwdr).*);

    prep();
    cfg = makeCfg();
    cfg.dst_stride = 0;
    cfg.bytes_per_pixel = 0;
    cfg.capture_format = c.k_ra8_ceu_fmt_data_enable;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdwdr).*);
}

test "board camera: XCLK divisor bounds and routing" {
    internalBoardCamPrep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_camera_xclk_start(0));

    var pclkd_hz: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_get_clock_hz(c.k_ra8_clock_id_pclkd, &pclkd_hz));
    try std.testing.expect(pclkd_hz != 0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_camera_xclk_start(pclkd_hz));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_camera_xclk_start(1));

    const xclk: c.ra8_port_pin_t = c.k_ra8_board_cam_xclk;
    const freq: u32 = pclkd_hz / k_board_cam_xclk_div;
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.claim(xclk, "test.camera.xclk"));
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8_board_camera_xclk_start(freq));
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.release(xclk));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_camera_xclk_start(freq));
    try std.testing.expect(fw_core.pin_validator.isClaimed(xclk));
    const period: u32 = pclkd_hz / freq;
    const gpt = soc.gpt.ra8_gpt(k_board_cam_gpt_channel);
    try std.testing.expect(gpt != null);
    try std.testing.expectEqual(period - 1, gpt.?.GTPR);
    try std.testing.expectEqual(period / 2, gpt.?.GTCCR[0]);
}

test "board camera: SW4-6 override selects the parallel path" {
    internalBoardCamPrep();
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_board_camera_select_parallel());

    internalBoardCamPrep();
    const reg = soc.i2c.ra8_i2c_regs(c.k_ra8_board_camera_i2c_channel).?;
    reg.*.ICSR2 = soc.i2c.k_ra8_i2c_msk_icsr2_tdre | soc.i2c.k_ra8_i2c_msk_icsr2_tend;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_camera_select_parallel());
    try std.testing.expectEqual(k_board_cam_sw46_mask, reg.*.ICDRT);
}

test "board camera: parallel pins route to the CEU" {
    internalBoardCamPrep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_camera_route_parallel_pins());
    try std.testing.expect(fw_core.pin_validator.isClaimed(c.k_ra8_board_cam_d0));
    try std.testing.expect(fw_core.pin_validator.isClaimed(c.k_ra8_board_cam_d7));
    try std.testing.expect(fw_core.pin_validator.isClaimed(c.k_ra8_board_cam_vsync));
    try std.testing.expect(fw_core.pin_validator.isClaimed(c.k_ra8_board_cam_hsync));
    try std.testing.expect(fw_core.pin_validator.isClaimed(c.k_ra8_board_cam_pclk));

    const d0: c.ra8_port_pin_t = c.k_ra8_board_cam_d0;
    const expected_pfs: u32 = soc.pfs.k_ra8_pfs_mask_pmr | (@as(u32, c.k_ra8_psel_ceu) << soc.pfs.k_ra8_pfs_bit_psel0);
    try std.testing.expectEqual(expected_pfs, soc.pfs.ra8_pfs_pmn(c.RA8_PIN_PORT(d0), c.RA8_PIN_PIN(d0)).?.*);

    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8_board_camera_route_parallel_pins());
}

test "board camera: reset pulses CAM_RST and releases it" {
    internalBoardCamPrep();
    const rst: c.ra8_port_pin_t = c.k_ra8_board_cam_rst;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_camera_reset());
    try std.testing.expect(fw_core.pin_validator.isClaimed(rst));
    const port = soc.port.ra8_port(c.RA8_PIN_PORT(rst));
    try std.testing.expect(port != null);
    try std.testing.expectEqual(@as(u32, 1) << @intCast(c.RA8_PIN_PIN(rst)), port.?.PCNTR3);

    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8_board_camera_reset());
}
