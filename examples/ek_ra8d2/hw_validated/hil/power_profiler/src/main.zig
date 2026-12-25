const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u32 = 0;

const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const k_ra8_sleep_mode_sleep: u8 = 0;
const k_ra8_lpm_ulpt_default_isr_prio: u8 = 4;
const k_ra8_lpm_dcssmode_128us: u8 = 1;
const k_ra8_lpm_ss2lp_default: u8 = 0;

const k_ra8_power_profile_max_regions: usize = 16;
const k_region_active: u8 = 0;
const k_region_sleep: u8 = 1;
const k_region_software_standby: u8 = 2;
const k_region_deep_standby: u8 = 3;

const k_pp_demo_baud: u32 = 115200;
const k_pp_demo_period_ms: u32 = 1000;
const k_pp_demo_standby_ms: u32 = 50;
const k_pp_demo_busy_iters: u32 = 100000;
const k_pp_demo_us_per_ms: u64 = 1000;
const k_pp_demo_uint_dec_max: usize = 20;
const k_pp_demo_print_buf: usize = 128;

const Ra8BoardBringupCfg = board.bringup.Cfg;

const Ra8BoardBringupOut = board.bringup.Rates;

const Ra8LpmConfig = extern struct {
    io_port_keep: bool,
    opa_bus_keep: bool,
    sscr_fast_return: bool,
    dcdc_softstart: u8,
    sscr_low_power: u8,
};

const PpNowUsFn = *const fn (?*anyopaque) callconv(.c) u64;

const Ra8PowerProfileConfig = extern struct {
    pulse: ?*const anyopaque = null,
    now_us: ?PpNowUsFn = null,
    user_ctx_gpio: ?*anyopaque = null,
    user_ctx_time: ?*anyopaque = null,
};

const Ra8PowerProfileRegionStats = extern struct {
    entries: u64 = 0,
    exits: u64 = 0,
    total_time_us: u64 = 0,
    last_enter_us: u64 = 0,
    is_open: bool = false,
};

const Ra8PowerProfileStats = extern struct {
    regions: [k_ra8_power_profile_max_regions]Ra8PowerProfileRegionStats,
};

extern fn ra8_lpm_ulpt_standby_ms(ms: u32) callconv(.c) u16;
extern fn fw_power_profile_init(cfg: *const Ra8PowerProfileConfig) callconv(.c) u16;
extern fn fw_power_profile_mark_enter(region_id: u8) callconv(.c) u16;
extern fn fw_power_profile_mark_exit(region_id: u8) callconv(.c) u16;
extern fn fw_power_profile_get_stats(out: *Ra8PowerProfileStats) callconv(.c) u16;

const k_pp_demo_pass_msg = "pp: profile OK\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn ppDemoNowUs(_: ?*anyopaque) callconv(.c) u64 {
    return @as(u64, core.time.ms()) * k_pp_demo_us_per_ms;
}

fn setupOrHalt() void {
    const bcfg = Ra8BoardBringupCfg{ .console_baud = k_pp_demo_baud };
    var bout = Ra8BoardBringupOut{};
    if (board.bringup.run(&bcfg, &bout) != k_ra8_ok) panicHalt();

    const lpm_cfg = Ra8LpmConfig{
        .io_port_keep = false,
        .opa_bus_keep = true,
        .sscr_fast_return = true,
        .dcdc_softstart = k_ra8_lpm_dcssmode_128us,
        .sscr_low_power = k_ra8_lpm_ss2lp_default,
    };
    if (hal.abi.ra8_lpm_prcr_unlock() != k_ra8_ok) panicHalt();
    const lpm_err = hal.abi.ra8_lpm_init(&lpm_cfg);
    if (hal.abi.ra8_lpm_prcr_relock() != k_ra8_ok) panicHalt();
    if (lpm_err != k_ra8_ok) panicHalt();
    if (hal.isr.init() != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_lpm_ulpt_wake_prepare(null, null, k_ra8_lpm_ulpt_default_isr_prio) != k_ra8_ok) panicHalt();

    const pp_cfg = Ra8PowerProfileConfig{
        .pulse = null,
        .now_us = ppDemoNowUs,
        .user_ctx_gpio = null,
        .user_ctx_time = null,
    };
    if (fw_power_profile_init(&pp_cfg) != k_ra8_ok) panicHalt();
    if (board.leds.init(k_ra8_board_led1) != k_ra8_ok) panicHalt();
    if (board.leds.init(k_ra8_board_led2) != k_ra8_ok) panicHalt();
}

fn cycleModes() bool {
    if (fw_power_profile_mark_enter(k_region_active) != k_ra8_ok) return false;
    var i: u32 = 0;
    while (i < k_pp_demo_busy_iters) : (i += 1) {
        asm volatile ("" ::: .{ .memory = true });
    }
    if (fw_power_profile_mark_exit(k_region_active) != k_ra8_ok) return false;

    if (fw_power_profile_mark_enter(k_region_sleep) != k_ra8_ok) return false;
    if (hal.abi.ra8_lpm_prcr_unlock() != k_ra8_ok) return false;
    const sleep_err = hal.abi.ra8_lpm_enter_sleep(k_ra8_sleep_mode_sleep);
    if (hal.abi.ra8_lpm_prcr_relock() != k_ra8_ok) return false;
    if (sleep_err != k_ra8_ok) return false;
    if (fw_power_profile_mark_exit(k_region_sleep) != k_ra8_ok) return false;

    if (fw_power_profile_mark_enter(k_region_software_standby) != k_ra8_ok) return false;
    const standby_err = ra8_lpm_ulpt_standby_ms(k_pp_demo_standby_ms);
    const st_exit_err = fw_power_profile_mark_exit(k_region_software_standby);
    if (standby_err != k_ra8_ok or st_exit_err != k_ra8_ok) return false;

    return true;
}

fn uintToDec(dst: []u8, v_in: u64) usize {
    if (dst.len == 0) return 0;
    var tmp: [k_pp_demo_uint_dec_max]u8 = undefined;
    var n: usize = 0;
    var r = v_in;
    if (r == 0) {
        dst[0] = '0';
        return 1;
    }
    while (r > 0 and n < k_pp_demo_uint_dec_max) {
        tmp[n] = @intCast('0' + (r % 10));
        r /= 10;
        n += 1;
    }
    const out_n = @min(n, dst.len);
    var i: usize = 0;
    while (i < out_n) : (i += 1) {
        dst[i] = tmp[n - 1 - i];
    }
    return out_n;
}

fn appendField(buf: *[k_pp_demo_print_buf]u8, off_in: usize, tag: []const u8, val: u64) usize {
    var off: usize = @min(off_in, buf.len);
    const tag_n = @min(tag.len, buf.len - off);
    if (tag_n > 0) {
        @memcpy(buf[off..][0..tag_n], tag[0..tag_n]);
        off += tag_n;
    }
    off += uintToDec(buf[off..], val);
    return off;
}

fn formatLine(out: *[k_pp_demo_print_buf]u8, stats: *const Ra8PowerProfileStats) usize {
    var off: usize = 0;
    off = appendField(out, off, "pp: a=", stats.regions[k_region_active].total_time_us);
    off = appendField(out, off, " s=", stats.regions[k_region_sleep].total_time_us);
    off = appendField(out, off, " d=", stats.regions[k_region_deep_standby].total_time_us);
    off = appendField(out, off, " st=", stats.regions[k_region_software_standby].total_time_us);
    const suffix = " us\r\n";
    const suf_n = @min(suffix.len, out.len - off);
    if (suf_n > 0) {
        @memcpy(out[off..][0..suf_n], suffix[0..suf_n]);
        off += suf_n;
    }
    return off;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    while (true) {
        var profile_ok = true;
        if (!cycleModes()) {
            profile_ok = false;
            _ = board.leds.on(k_ra8_board_led2);
            const fail_banner = "pp: FAIL cycle_modes\r\n";
            _ = board.console.write(fail_banner);
        }
        var stats = std.mem.zeroes(Ra8PowerProfileStats);
        if (fw_power_profile_get_stats(&stats) != k_ra8_ok) {
            profile_ok = false;
            _ = board.leds.on(k_ra8_board_led2);
            const stats_fail = "pp: FAIL get_stats\r\n";
            _ = board.console.write(stats_fail);
        }
        var out: [k_pp_demo_print_buf]u8 = @splat(0);
        const off = formatLine(&out, &stats);
        if (board.console.write(out[0..off]) != k_ra8_ok) break;
        if (profile_ok) {
            _ = board.console.write(k_pp_demo_pass_msg);
        }
        if (board.leds.toggle(k_ra8_board_led1) != k_ra8_ok) break;
        core.time.delayMs(k_pp_demo_period_ms);
    }
    panicHalt();
}
