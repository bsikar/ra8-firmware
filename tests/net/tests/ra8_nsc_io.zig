//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for libs/security/ra8_nsc/src/ra8_nsc_io.zig.
//! Exercises timer, analog, CRC, display, audio, and Ethernet veneer
//! forwarding and null validation against host peripheral fakes.

const std = @import("std");
const ra8_regs = @import("ra8_regs");
const hal = @import("ra8_hal");
const ra8_nsc = @import("ra8_nsc");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;
const fw_core = @import("fw_core");

const t_pwm_period: u16 = 1000;
const t_pwm_duty: u16 = 500;
const t_screen_w: u16 = 800;
const t_screen_h: u16 = 480;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.mstp.init();
}

test "ra8_nsc_gpt_init forwards + null rejected" {
    prep();
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_gpt_init(0, null));
    var cfg: hal.gpt.Cfg = std.mem.zeroInit(hal.gpt.Cfg, .{});
    cfg.mode = hal.gpt.Mode.saw_pwm;
    cfg.prescaler = @as(u8, 1);
    cfg.period = t_pwm_period;
    cfg.duty_a = t_pwm_duty;
    cfg.duty_b = 0;
    cfg.auto_start = true;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_gpt_init(0, @ptrCast(&cfg)));
    var cnt: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_gpt_read(0, &cnt));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_gpt_read(0, null));
}

test "ra8_nsc_{adc,dac_b,acmphs}_init forwards" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_adc_init());
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_dac_b_init());
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_acmphs_init());
    var raw: u16 = 0;
    // The host ADC fake does not set conversion-done flags, so the driver
    // returns hw_timeout. The veneer test checks forwarding + null-ptr guard.
    _ = ra8_nsc.ra8_nsc_adc_read_channel(0, &raw);
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_adc_read_channel(0, null));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_dac_b_write(0, 0x800));
    var lvl: ra8_regs.common.Ra8Level = ra8_regs.common.ra8_level_low;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_acmphs_read_output(0, &lvl));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_acmphs_read_output(0, null));
}

test "ra8_nsc_crc_init + compute" {
    prep();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_crc_init(ra8_regs.crc.ra8_crc_poly_16_ccitt));
    var out: u32 = 0;
    const data: u8 = 0xAA;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_crc_compute(@ptrCast(&data), 1, &out));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_crc_compute(null, 1, &out));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_crc_compute(@ptrCast(&data), 1, null));
}

test "ra8_nsc_{glcdc,sdramc,pdm,eth,dcache} forwards" {
    prep();
    fw_core.pin_validator.reset();
    var glcfg: hal.glcdc.Config = std.mem.zeroInit(hal.glcdc.Config, .{});
    glcfg.width_px = t_screen_w;
    glcfg.height_px = t_screen_h;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_sdramc_init());
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_glcdc_init(@ptrCast(&glcfg)));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_glcdc_init(null));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_glcdc_set_background_color(0));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_glcdc_start(true));
    var dummy_fb: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_glcdc_layer1_show(@intFromPtr(&dummy_fb)));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_glcdc_layer1_show(0));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_dcache_clean_by_addr(&dummy_fb, @sizeOf(@TypeOf(dummy_fb))));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_dcache_clean_by_addr(null, 4));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_glcdc_deinit());
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_pdm_init());
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_eth_init());
}
