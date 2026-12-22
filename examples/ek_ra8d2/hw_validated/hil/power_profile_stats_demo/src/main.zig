// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! First consumer of fw_power_profile: region accounting end to end.

const k_pp_uart_chan: u8 = 8;
const k_pp_console_baud: u32 = 115200;
const k_pp_t0_us: u64 = 1000;
const k_pp_active_a_us: u32 = 250;
const k_pp_gap_us: u32 = 40;
const k_pp_active_b_us: u32 = 150;
const k_pp_sleep_us: u32 = 900;
const k_pp_standby_us: u32 = 500;
const k_pp_post_reset_us: u32 = 75;
const k_pp_edges_closed: u32 = 2;

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_arg: u16 = 259;
const k_ra8_power_profile_max_regions: usize = 16;
const k_ra8_power_profile_region_active: u8 = 0;
const k_ra8_power_profile_region_sleep: u8 = 1;
const k_ra8_power_profile_region_software_standby: u8 = 2;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const IoStream = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const RegionStats = extern struct {
    entries: u64 = 0,
    exits: u64 = 0,
    total_time_us: u64 = 0,
    last_enter_us: u64 = 0,
    is_open: bool = false,
};

const ProfileStats = extern struct {
    regions: [k_ra8_power_profile_max_regions]RegionStats = @splat(.{}),
};

const PulseFn = ?*const fn (ctx: ?*anyopaque, region_id: u8, entering: bool) callconv(.c) void;
const NowUsFn = ?*const fn (ctx: ?*anyopaque) callconv(.c) u64;

const ProfileConfig = extern struct {
    pulse: PulseFn = null,
    now_us: NowUsFn = null,
    user_ctx_gpio: ?*anyopaque = null,
    user_ctx_time: ?*anyopaque = null,
};

const PpProbe = struct {
    now_us: u64 = k_pp_t0_us,
    enter_edges: u32 = 0,
    exit_edges: u32 = 0,
};

extern fn ra8_log_init() callconv(.c) void;
inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_console_stream(out: *IoStream) u16 {
    const Abi = struct {
        extern fn ra8_board_console_stream(out: *IoStream) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_console_stream(out));
}
extern fn ra8_io_log_attach(s: *IoStream) callconv(.c) u16;
extern fn ra8_io_stream_puts(s: *IoStream, str: [*:0]const u8) callconv(.c) u16;
extern fn ra8_sci_flush(channel: u8) callconv(.c) u16;
extern fn fw_power_profile_init(cfg: *const ProfileConfig) callconv(.c) u16;
extern fn fw_power_profile_mark_enter(region_id: u8) callconv(.c) u16;
extern fn fw_power_profile_mark_exit(region_id: u8) callconv(.c) u16;
extern fn fw_power_profile_get_stats(out_stats: *ProfileStats) callconv(.c) u16;
extern fn fw_power_profile_reset_stats() callconv(.c) u16;

var s_probe = PpProbe{};
var s_uart = IoStream{};

fn internalPrint(text: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, text);
}

fn internalNowUs(ctx: ?*anyopaque) callconv(.c) u64 {
    const probe: *const PpProbe = @ptrCast(@alignCast(ctx orelse return 0));
    return probe.now_us;
}

fn internalPulse(ctx: ?*anyopaque, _: u8, entering: bool) callconv(.c) void {
    const probe: *PpProbe = @ptrCast(@alignCast(ctx orelse return));
    if (entering) {
        probe.enter_edges += 1;
    } else {
        probe.exit_edges += 1;
    }
}

fn internalAdvance(delta_us: u32) void {
    s_probe.now_us += delta_us;
}

fn internalClosedStay(region: u8, span_us: u32) u16 {
    const err = fw_power_profile_mark_enter(region);
    if (err != k_ra8_ok) return err;
    internalAdvance(span_us);
    return fw_power_profile_mark_exit(region);
}

fn internalWalkTimeline() u16 {
    const cfg = ProfileConfig{
        .pulse = internalPulse,
        .now_us = internalNowUs,
        .user_ctx_gpio = &s_probe,
        .user_ctx_time = &s_probe,
    };
    var err = fw_power_profile_init(&cfg);
    if (err != k_ra8_ok) return err;

    err = internalClosedStay(k_ra8_power_profile_region_active, k_pp_active_a_us);
    if (err != k_ra8_ok) return err;

    internalAdvance(k_pp_gap_us);

    err = internalClosedStay(k_ra8_power_profile_region_active, k_pp_active_b_us);
    if (err != k_ra8_ok) return err;

    err = internalClosedStay(k_ra8_power_profile_region_sleep, k_pp_sleep_us);
    if (err != k_ra8_ok) return err;

    err = fw_power_profile_mark_enter(k_ra8_power_profile_region_software_standby);
    if (err != k_ra8_ok) return err;

    internalAdvance(k_pp_standby_us);
    return k_ra8_ok;
}

fn internalCheckStats() u16 {
    var stats = ProfileStats{};
    const err = fw_power_profile_get_stats(&stats);
    if (err != k_ra8_ok) return err;

    const active = &stats.regions[k_ra8_power_profile_region_active];
    const sleep = &stats.regions[k_ra8_power_profile_region_sleep];
    const standby = &stats.regions[k_ra8_power_profile_region_software_standby];

    const want_active: u64 = @as(u64, k_pp_active_a_us) + @as(u64, k_pp_active_b_us);
    const want_open_at: u64 = k_pp_t0_us + want_active + @as(u64, k_pp_gap_us) + @as(u64, k_pp_sleep_us);

    const active_ok = (active.entries == 2) and (active.exits == 2) and
        (active.total_time_us == want_active) and !active.is_open;
    const sleep_ok = (sleep.entries == 1) and (sleep.exits == 1) and
        (sleep.total_time_us == k_pp_sleep_us) and !sleep.is_open;
    const standby_ok = (standby.entries == 1) and (standby.exits == 0) and
        (standby.total_time_us == 0) and standby.is_open and
        (standby.last_enter_us == want_open_at);

    return if (active_ok and sleep_ok and standby_ok) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn internalCheckEdges() u16 {
    const closed_regions: u32 = 3;
    const want_exits = closed_regions;
    const want_enters = closed_regions + 1;
    const counted = (s_probe.enter_edges == want_enters) and
        (s_probe.exit_edges == want_exits) and
        ((want_enters + want_exits) == ((closed_regions * k_pp_edges_closed) + 1));
    return if (counted) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn internalCheckReset() u16 {
    var err = fw_power_profile_reset_stats();
    if (err != k_ra8_ok) return err;

    var cleared = ProfileStats{};
    err = fw_power_profile_get_stats(&cleared);
    if (err != k_ra8_ok) return err;

    const was_active = &cleared.regions[k_ra8_power_profile_region_active];
    if (was_active.entries != 0 or was_active.total_time_us != 0) {
        return k_ra8_err_invalid_arg;
    }

    err = internalClosedStay(k_ra8_power_profile_region_active, k_pp_post_reset_us);
    if (err != k_ra8_ok) return err;

    var again = ProfileStats{};
    err = fw_power_profile_get_stats(&again);
    if (err != k_ra8_ok) return err;

    const fresh = &again.regions[k_ra8_power_profile_region_active];
    const clean = (fresh.entries == 1) and (fresh.exits == 1) and
        (fresh.total_time_us == k_pp_post_reset_us);
    return if (clean) k_ra8_ok else k_ra8_err_invalid_arg;
}

pub fn main() void {
    ra8_log_init();
    const bringup_cfg = BringupCfg{ .console_baud = k_pp_console_baud };
    var bringup_out = BringupOut{};
    const bringup_err = ra8_board_bringup(&bringup_cfg, &bringup_out);
    _ = ra8_board_console_stream(&s_uart);
    _ = ra8_io_log_attach(&s_uart);
    internalPrint("power_profile_stats_demo: boot\r\n");
    if (bringup_err != k_ra8_ok) {
        internalPrint("power_profile_stats_demo: bringup FAIL\r\n");
        _ = ra8_sci_flush(k_pp_uart_chan);
        while (true) {}
    }

    var pass = true;
    if (internalWalkTimeline() == k_ra8_ok) {
        internalPrint("power_profile_stats_demo: timeline PASS\r\n");
    } else {
        internalPrint("power_profile_stats_demo: timeline FAIL\r\n");
        pass = false;
    }

    if (internalCheckStats() == k_ra8_ok) {
        internalPrint("power_profile_stats_demo: accounting PASS\r\n");
    } else {
        internalPrint("power_profile_stats_demo: accounting FAIL\r\n");
        pass = false;
    }

    if (internalCheckEdges() == k_ra8_ok) {
        internalPrint("power_profile_stats_demo: edges PASS\r\n");
    } else {
        internalPrint("power_profile_stats_demo: edges FAIL\r\n");
        pass = false;
    }

    if (internalCheckReset() == k_ra8_ok) {
        internalPrint("power_profile_stats_demo: reset PASS\r\n");
    } else {
        internalPrint("power_profile_stats_demo: reset FAIL\r\n");
        pass = false;
    }

    internalPrint(if (pass) "power_profile_stats_demo: ALL PASS\r\n" else "power_profile_stats_demo: ALL FAIL\r\n");
    _ = ra8_sci_flush(k_pp_uart_chan);
    while (true) {}
}
