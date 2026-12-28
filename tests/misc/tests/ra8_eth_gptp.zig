// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_eth_gptp`.

const std = @import("std");
const c = @import("misc_eth_api");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");

const fix_hz_50m: u32 = 50_000_000;
const fix_hz_100m: u32 = 100_000_000;
const fix_hz_125m: u32 = 125_000_000;
const fix_hz_200m: u32 = 200_000_000;
const fix_hz_250m: u32 = 250_000_000;
const fix_hz_too_slow: u32 = 31_250_000;
const fix_tiv_50m: u32 = 0xA0000000;
const fix_tiv_100m: u32 = 0x50000000;
const fix_tiv_125m: u32 = 0x40000000;
const fix_tiv_200m: u32 = 0x28000000;
const fix_tiv_250m: u32 = 0x20000000;

const probe_ipv: u32 = 0x00000003;
const probe_all_ones: u32 = 0xFFFFFFFF;
const probe_nsec: u32 = 0x0AAAAAAA;
const probe_sec_lo: u32 = 0x12345678;
const probe_sec_hi: u32 = 0x0000BEEF;
const probe_avtp_lo: u32 = 0xCAFEBABE;
const probe_avtp_hi: u32 = 0x1EEE1588;
const probe_tiv: u32 = 0x33333333;

const probe_off_sec: u64 = 0x0000BEEF12345678;
const probe_off_sec_bad: u64 = 0x0001000000000000;
const probe_off_nsec: u32 = 999_999_999;
const probe_off_nsec_bad: u32 = 1_000_000_000;

const probe_mask_nsec: u32 = 0x3FFFFFFF;
const probe_mask_sec_u: u64 = 0x0000FFFF;
const probe_shift_hi: u6 = 32;

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

fn arm125m() !void {
    const cfg: hal.eth.gptp.Cfg = .{ .clk_hz = fix_hz_125m };
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_init(&cfg));
}

test "gptp tiv from hz" {
    prep();
    var tiv: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(fix_hz_50m, &tiv));
    try std.testing.expectEqual(fix_tiv_50m, tiv);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(fix_hz_100m, &tiv));
    try std.testing.expectEqual(fix_tiv_100m, tiv);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(fix_hz_125m, &tiv));
    try std.testing.expectEqual(fix_tiv_125m, tiv);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(fix_hz_200m, &tiv));
    try std.testing.expectEqual(fix_tiv_200m, tiv);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(fix_hz_250m, &tiv));
    try std.testing.expectEqual(fix_tiv_250m, tiv);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(fix_hz_125m, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(0, &tiv));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(fix_hz_too_slow, &tiv));
}

test "gptp init" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_init(null));

    const bad: hal.eth.gptp.Cfg = .{ .clk_hz = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_init(&bad));

    const slow: hal.eth.gptp.Cfg = .{ .clk_hz = fix_hz_too_slow };
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, hal.eth.gptp.ra8_eth_gptp_init(&slow));

    try arm125m();
    const reg = soc.ether.ra8_gptp();
    try std.testing.expectEqual(fix_tiv_125m, reg.*.TIMER[soc.ether.k_ra8_gptp_timer_0].PTPTIVC);
    try std.testing.expectEqual(fix_tiv_125m, reg.*.TIMER[soc.ether.k_ra8_gptp_timer_1].PTPTIVC);
    try std.testing.expectEqual(@as(u32, 0), reg.*.TIMER[soc.ether.k_ra8_gptp_timer_0].PTPTOVCL);
    try std.testing.expectEqual(@as(u32, 0), reg.*.TIMER[soc.ether.k_ra8_gptp_timer_1].PTPTOVCU);
    try std.testing.expectEqual(@as(u32, 1) << @intCast(soc.ether.k_ra8_gptp_timer_1), reg.*.PTPTMDC);
}

test "gptp deinit" {
    prep();
    try arm125m();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_deinit());
    const reg = soc.ether.ra8_gptp();
    try std.testing.expectEqual(@as(u32, 0), reg.*.TIMER[soc.ether.k_ra8_gptp_timer_0].PTPTIVC);
    try std.testing.expectEqual(@as(u32, 0), reg.*.TIMER[soc.ether.k_ra8_gptp_timer_1].PTPTIVC);
}

test "gptp ip version" {
    prep();
    try arm125m();
    soc.ether.ra8_gptp().*.PTPIPV = probe_ipv;
    var version: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_ip_version(&version));
    try std.testing.expectEqual(probe_ipv, version);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_ip_version(null));
}

test "gptp timer enable/disable" {
    prep();
    try arm125m();
    const reg = soc.ether.ra8_gptp();

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_timer_enable(soc.ether.k_ra8_gptp_timer_1));
    try std.testing.expectEqual(@as(u32, 1) << @intCast(soc.ether.k_ra8_gptp_timer_1), reg.*.PTPTMEC);

    var enabled = false;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_timer_is_enabled(soc.ether.k_ra8_gptp_timer_1, &enabled));
    try std.testing.expect(enabled);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_timer_is_enabled(soc.ether.k_ra8_gptp_timer_0, &enabled));
    try std.testing.expect(!enabled);

    reg.*.PTPTMDC = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_timer_disable(soc.ether.k_ra8_gptp_timer_0));
    try std.testing.expectEqual(@as(u32, 1) << @intCast(soc.ether.k_ra8_gptp_timer_0), reg.*.PTPTMDC);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_timer_enable(soc.ether.k_ra8_gptp_timer_count));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_timer_disable(soc.ether.k_ra8_gptp_timer_count));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_timer_is_enabled(soc.ether.k_ra8_gptp_timer_count, &enabled));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_timer_is_enabled(soc.ether.k_ra8_gptp_timer_0, null));
}

test "gptp increment" {
    prep();
    try arm125m();

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_set_increment(soc.ether.k_ra8_gptp_timer_1, probe_tiv));
    var tiv: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_get_increment(soc.ether.k_ra8_gptp_timer_1, &tiv));
    try std.testing.expectEqual(probe_tiv, tiv);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_get_increment(soc.ether.k_ra8_gptp_timer_0, &tiv));
    try std.testing.expectEqual(fix_tiv_125m, tiv);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_set_increment(soc.ether.k_ra8_gptp_timer_count, probe_tiv));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_set_increment(soc.ether.k_ra8_gptp_timer_0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_get_increment(soc.ether.k_ra8_gptp_timer_count, &tiv));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_get_increment(soc.ether.k_ra8_gptp_timer_0, null));
}

test "gptp set offset" {
    prep();
    try arm125m();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.eth.gptp.ra8_eth_gptp_set_offset(soc.ether.k_ra8_gptp_timer_0, probe_off_sec, probe_off_nsec),
    );
    const t0 = &soc.ether.ra8_gptp().*.TIMER[soc.ether.k_ra8_gptp_timer_0];
    try std.testing.expectEqual(probe_sec_hi, t0.*.PTPTOVCU);
    try std.testing.expectEqual(probe_sec_lo, t0.*.PTPTOVCM);
    try std.testing.expectEqual(probe_off_nsec, t0.*.PTPTOVCL);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_set_offset(soc.ether.k_ra8_gptp_timer_count, 0, 0));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.eth.gptp.ra8_eth_gptp_set_offset(soc.ether.k_ra8_gptp_timer_0, probe_off_sec_bad, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.eth.gptp.ra8_eth_gptp_set_offset(soc.ether.k_ra8_gptp_timer_0, 0, probe_off_nsec_bad),
    );
}

test "gptp get time" {
    prep();
    try arm125m();
    const t1 = &soc.ether.ra8_gptp().*.TIMER[soc.ether.k_ra8_gptp_timer_1];
    t1.*.PTPGPTPTML = probe_nsec;
    t1.*.PTPGPTPTMM = probe_sec_lo;
    t1.*.PTPGPTPTMU = probe_sec_hi;

    var sec: u64 = 0;
    var nsec: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_get_time(soc.ether.k_ra8_gptp_timer_1, &sec, &nsec));
    try std.testing.expectEqual(probe_nsec, nsec);
    try std.testing.expectEqual((@as(u64, probe_sec_hi) << probe_shift_hi) | probe_sec_lo, sec);

    t1.*.PTPGPTPTML = probe_all_ones;
    t1.*.PTPGPTPTMU = probe_all_ones;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_get_time(soc.ether.k_ra8_gptp_timer_1, &sec, &nsec));
    try std.testing.expectEqual(probe_mask_nsec, nsec);
    try std.testing.expectEqual((probe_mask_sec_u << probe_shift_hi) | probe_sec_lo, sec);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_get_time(soc.ether.k_ra8_gptp_timer_count, &sec, &nsec));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_get_time(soc.ether.k_ra8_gptp_timer_0, null, &nsec));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_get_time(soc.ether.k_ra8_gptp_timer_0, &sec, null));
}

test "gptp get avtp ns" {
    prep();
    try arm125m();
    const t0 = &soc.ether.ra8_gptp().*.TIMER[soc.ether.k_ra8_gptp_timer_0];
    t0.*.PTPAVTPTML = probe_avtp_lo;
    t0.*.PTPAVTPTMU = probe_avtp_hi;

    var ns: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_get_avtp_ns(soc.ether.k_ra8_gptp_timer_0, &ns));
    try std.testing.expectEqual((@as(u64, probe_avtp_hi) << probe_shift_hi) | probe_avtp_lo, ns);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_get_avtp_ns(soc.ether.k_ra8_gptp_timer_count, &ns));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_get_avtp_ns(soc.ether.k_ra8_gptp_timer_0, null));
}

test "gptp power transition" {
    prep();
    try arm125m();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_enter_stop());
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_exit_stop());
    var tiv: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_get_increment(soc.ether.k_ra8_gptp_timer_0, &tiv));
    try std.testing.expectEqual(fix_tiv_125m, tiv);
}

test "gptp use before init" {
    prep();
    try arm125m();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_deinit());

    var word: u32 = 0;
    var sec: u64 = 0;
    var nsec: u32 = 0;
    var ns: u64 = 0;
    var enabled = false;

    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_deinit());
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_ip_version(&word));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_timer_enable(soc.ether.k_ra8_gptp_timer_0));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_timer_disable(soc.ether.k_ra8_gptp_timer_0));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_timer_is_enabled(soc.ether.k_ra8_gptp_timer_0, &enabled));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_set_increment(soc.ether.k_ra8_gptp_timer_0, probe_tiv));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_get_increment(soc.ether.k_ra8_gptp_timer_0, &word));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_set_offset(soc.ether.k_ra8_gptp_timer_0, 0, 0));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_get_time(soc.ether.k_ra8_gptp_timer_0, &sec, &nsec));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_get_avtp_ns(soc.ether.k_ra8_gptp_timer_0, &ns));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_enter_stop());
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_exit_stop());

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(fix_hz_125m, &word));
    try std.testing.expectEqual(fix_tiv_125m, word);
}

test "gptp mstp timeout" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRC));
    const cfg: hal.eth.gptp.Cfg = .{ .clk_hz = fix_hz_125m };
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.eth.gptp.ra8_eth_gptp_init(&cfg));

    var word: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_ip_version(&word));

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_deinit());
}
