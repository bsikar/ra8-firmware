// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_eth_gptp.c`.

const std = @import("std");
const c = @import("misc_part2_eth_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_fix_hz_50m: u32 = 50_000_000;
const k_fix_hz_100m: u32 = 100_000_000;
const k_fix_hz_125m: u32 = 125_000_000;
const k_fix_hz_200m: u32 = 200_000_000;
const k_fix_hz_250m: u32 = 250_000_000;
const k_fix_hz_too_slow: u32 = 31_250_000;
const k_fix_tiv_50m: u32 = 0xA0000000;
const k_fix_tiv_100m: u32 = 0x50000000;
const k_fix_tiv_125m: u32 = 0x40000000;
const k_fix_tiv_200m: u32 = 0x28000000;
const k_fix_tiv_250m: u32 = 0x20000000;

const k_probe_ipv: u32 = 0x00000003;
const k_probe_all_ones: u32 = 0xFFFFFFFF;
const k_probe_nsec: u32 = 0x0AAAAAAA;
const k_probe_sec_lo: u32 = 0x12345678;
const k_probe_sec_hi: u32 = 0x0000BEEF;
const k_probe_avtp_lo: u32 = 0xCAFEBABE;
const k_probe_avtp_hi: u32 = 0x1EEE1588;
const k_probe_tiv: u32 = 0x33333333;

const k_probe_off_sec: u64 = 0x0000BEEF12345678;
const k_probe_off_sec_bad: u64 = 0x0001000000000000;
const k_probe_off_nsec: u32 = 999_999_999;
const k_probe_off_nsec_bad: u32 = 1_000_000_000;

const k_probe_mask_nsec: u32 = 0x3FFFFFFF;
const k_probe_mask_sec_u: u64 = 0x0000FFFF;
const k_probe_shift_hi: u6 = 32;

fn internalPrep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

fn internalArm125m() !void {
    const cfg: hal.eth.gptp.Cfg = .{ .clk_hz = k_fix_hz_125m };
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_init(&cfg));
}

test "gptp tiv from hz" {
    internalPrep();
    var tiv: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(k_fix_hz_50m, &tiv));
    try std.testing.expectEqual(k_fix_tiv_50m, tiv);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(k_fix_hz_100m, &tiv));
    try std.testing.expectEqual(k_fix_tiv_100m, tiv);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(k_fix_hz_125m, &tiv));
    try std.testing.expectEqual(k_fix_tiv_125m, tiv);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(k_fix_hz_200m, &tiv));
    try std.testing.expectEqual(k_fix_tiv_200m, tiv);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(k_fix_hz_250m, &tiv));
    try std.testing.expectEqual(k_fix_tiv_250m, tiv);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(k_fix_hz_125m, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(0, &tiv));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(k_fix_hz_too_slow, &tiv));
}

test "gptp init" {
    internalPrep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_init(null));

    const bad: hal.eth.gptp.Cfg = .{ .clk_hz = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_init(&bad));

    const slow: hal.eth.gptp.Cfg = .{ .clk_hz = k_fix_hz_too_slow };
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, hal.eth.gptp.ra8_eth_gptp_init(&slow));

    try internalArm125m();
    const reg = soc.ether.ra8_gptp();
    try std.testing.expectEqual(k_fix_tiv_125m, reg.*.TIMER[soc.ether.k_ra8_gptp_timer_0].PTPTIVC);
    try std.testing.expectEqual(k_fix_tiv_125m, reg.*.TIMER[soc.ether.k_ra8_gptp_timer_1].PTPTIVC);
    try std.testing.expectEqual(@as(u32, 0), reg.*.TIMER[soc.ether.k_ra8_gptp_timer_0].PTPTOVCL);
    try std.testing.expectEqual(@as(u32, 0), reg.*.TIMER[soc.ether.k_ra8_gptp_timer_1].PTPTOVCU);
    try std.testing.expectEqual(@as(u32, 1) << @intCast(soc.ether.k_ra8_gptp_timer_1), reg.*.PTPTMDC);
}

test "gptp deinit" {
    internalPrep();
    try internalArm125m();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_deinit());
    const reg = soc.ether.ra8_gptp();
    try std.testing.expectEqual(@as(u32, 0), reg.*.TIMER[soc.ether.k_ra8_gptp_timer_0].PTPTIVC);
    try std.testing.expectEqual(@as(u32, 0), reg.*.TIMER[soc.ether.k_ra8_gptp_timer_1].PTPTIVC);
}

test "gptp ip version" {
    internalPrep();
    try internalArm125m();
    soc.ether.ra8_gptp().*.PTPIPV = k_probe_ipv;
    var version: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_ip_version(&version));
    try std.testing.expectEqual(k_probe_ipv, version);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_ip_version(null));
}

test "gptp timer enable/disable" {
    internalPrep();
    try internalArm125m();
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
    internalPrep();
    try internalArm125m();

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_set_increment(soc.ether.k_ra8_gptp_timer_1, k_probe_tiv));
    var tiv: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_get_increment(soc.ether.k_ra8_gptp_timer_1, &tiv));
    try std.testing.expectEqual(k_probe_tiv, tiv);
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_get_increment(soc.ether.k_ra8_gptp_timer_0, &tiv));
    try std.testing.expectEqual(k_fix_tiv_125m, tiv);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_set_increment(soc.ether.k_ra8_gptp_timer_count, k_probe_tiv));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_set_increment(soc.ether.k_ra8_gptp_timer_0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_get_increment(soc.ether.k_ra8_gptp_timer_count, &tiv));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_get_increment(soc.ether.k_ra8_gptp_timer_0, null));
}

test "gptp set offset" {
    internalPrep();
    try internalArm125m();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.eth.gptp.ra8_eth_gptp_set_offset(soc.ether.k_ra8_gptp_timer_0, k_probe_off_sec, k_probe_off_nsec),
    );
    const t0 = &soc.ether.ra8_gptp().*.TIMER[soc.ether.k_ra8_gptp_timer_0];
    try std.testing.expectEqual(k_probe_sec_hi, t0.*.PTPTOVCU);
    try std.testing.expectEqual(k_probe_sec_lo, t0.*.PTPTOVCM);
    try std.testing.expectEqual(k_probe_off_nsec, t0.*.PTPTOVCL);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_set_offset(soc.ether.k_ra8_gptp_timer_count, 0, 0));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.eth.gptp.ra8_eth_gptp_set_offset(soc.ether.k_ra8_gptp_timer_0, k_probe_off_sec_bad, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.eth.gptp.ra8_eth_gptp_set_offset(soc.ether.k_ra8_gptp_timer_0, 0, k_probe_off_nsec_bad),
    );
}

test "gptp get time" {
    internalPrep();
    try internalArm125m();
    const t1 = &soc.ether.ra8_gptp().*.TIMER[soc.ether.k_ra8_gptp_timer_1];
    t1.*.PTPGPTPTML = k_probe_nsec;
    t1.*.PTPGPTPTMM = k_probe_sec_lo;
    t1.*.PTPGPTPTMU = k_probe_sec_hi;

    var sec: u64 = 0;
    var nsec: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_get_time(soc.ether.k_ra8_gptp_timer_1, &sec, &nsec));
    try std.testing.expectEqual(k_probe_nsec, nsec);
    try std.testing.expectEqual((@as(u64, k_probe_sec_hi) << k_probe_shift_hi) | k_probe_sec_lo, sec);

    t1.*.PTPGPTPTML = k_probe_all_ones;
    t1.*.PTPGPTPTMU = k_probe_all_ones;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_get_time(soc.ether.k_ra8_gptp_timer_1, &sec, &nsec));
    try std.testing.expectEqual(k_probe_mask_nsec, nsec);
    try std.testing.expectEqual((k_probe_mask_sec_u << k_probe_shift_hi) | k_probe_sec_lo, sec);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_get_time(soc.ether.k_ra8_gptp_timer_count, &sec, &nsec));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_get_time(soc.ether.k_ra8_gptp_timer_0, null, &nsec));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_get_time(soc.ether.k_ra8_gptp_timer_0, &sec, null));
}

test "gptp get avtp ns" {
    internalPrep();
    try internalArm125m();
    const t0 = &soc.ether.ra8_gptp().*.TIMER[soc.ether.k_ra8_gptp_timer_0];
    t0.*.PTPAVTPTML = k_probe_avtp_lo;
    t0.*.PTPAVTPTMU = k_probe_avtp_hi;

    var ns: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_get_avtp_ns(soc.ether.k_ra8_gptp_timer_0, &ns));
    try std.testing.expectEqual((@as(u64, k_probe_avtp_hi) << k_probe_shift_hi) | k_probe_avtp_lo, ns);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.eth.gptp.ra8_eth_gptp_get_avtp_ns(soc.ether.k_ra8_gptp_timer_count, &ns));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.eth.gptp.ra8_eth_gptp_get_avtp_ns(soc.ether.k_ra8_gptp_timer_0, null));
}

test "gptp power transition" {
    internalPrep();
    try internalArm125m();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_enter_stop());
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_exit_stop());
    var tiv: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_get_increment(soc.ether.k_ra8_gptp_timer_0, &tiv));
    try std.testing.expectEqual(k_fix_tiv_125m, tiv);
}

test "gptp use before init" {
    internalPrep();
    try internalArm125m();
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
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_set_increment(soc.ether.k_ra8_gptp_timer_0, k_probe_tiv));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_get_increment(soc.ether.k_ra8_gptp_timer_0, &word));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_set_offset(soc.ether.k_ra8_gptp_timer_0, 0, 0));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_get_time(soc.ether.k_ra8_gptp_timer_0, &sec, &nsec));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_get_avtp_ns(soc.ether.k_ra8_gptp_timer_0, &ns));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_enter_stop());
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_exit_stop());

    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_tiv_from_hz(k_fix_hz_125m, &word));
    try std.testing.expectEqual(k_fix_tiv_125m, word);
}

test "gptp mstp timeout" {
    internalPrep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRC));
    const cfg: hal.eth.gptp.Cfg = .{ .clk_hz = k_fix_hz_125m };
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.eth.gptp.ra8_eth_gptp_init(&cfg));

    var word: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.eth.gptp.ra8_eth_gptp_ip_version(&word));

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.eth.gptp.ra8_eth_gptp_deinit());
}
