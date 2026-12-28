// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! First consumer of fw_power_profile: region accounting end to end.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const io = @import("ra8_io");
const fw_power_profile = @import("fw_power_profile");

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
const k_ra8_power_profile_region_active: u8 = 0;
const k_ra8_power_profile_region_sleep: u8 = 1;
const k_ra8_power_profile_region_software_standby: u8 = 2;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const IoStream = io.Stream;

const PpProbe = struct {
    now_us: u64 = k_pp_t0_us,
    enter_edges: u32 = 0,
    exit_edges: u32 = 0,
};

var s_probe = PpProbe{};
var s_profiler: fw_power_profile.Profiler = .{};
var s_uart: IoStream = .{ .iface = null, .ctx = null };

fn internalPrint(text: [:0]const u8) void {
    _ = io.abi.ra8_io_stream_puts(&s_uart, text.ptr);
}

fn internalMarkEnter(region: u8) u16 {
    if (!fw_power_profile.Profiler.inRange(region)) return k_ra8_err_invalid_arg;
    s_probe.enter_edges += 1;
    s_profiler.markEnter(region, s_probe.now_us);
    return k_ra8_ok;
}

fn internalMarkExit(region: u8) u16 {
    if (!fw_power_profile.Profiler.inRange(region)) return k_ra8_err_invalid_arg;
    s_probe.exit_edges += 1;
    return if (s_profiler.markExit(region, s_probe.now_us) == .closed) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn internalAdvance(delta_us: u32) void {
    s_probe.now_us += delta_us;
}

fn internalClosedStay(region: u8, span_us: u32) u16 {
    const err = internalMarkEnter(region);
    if (err != k_ra8_ok) return err;
    internalAdvance(span_us);
    return internalMarkExit(region);
}

fn internalWalkTimeline() u16 {
    s_profiler.reset();

    var err = internalClosedStay(k_ra8_power_profile_region_active, k_pp_active_a_us);
    if (err != k_ra8_ok) return err;

    internalAdvance(k_pp_gap_us);

    err = internalClosedStay(k_ra8_power_profile_region_active, k_pp_active_b_us);
    if (err != k_ra8_ok) return err;

    err = internalClosedStay(k_ra8_power_profile_region_sleep, k_pp_sleep_us);
    if (err != k_ra8_ok) return err;

    err = internalMarkEnter(k_ra8_power_profile_region_software_standby);
    if (err != k_ra8_ok) return err;

    internalAdvance(k_pp_standby_us);
    return k_ra8_ok;
}

fn internalCheckStats() u16 {
    const stats = &s_profiler.stats;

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
    s_profiler.reset();

    const was_active = &s_profiler.stats.regions[k_ra8_power_profile_region_active];
    if (was_active.entries != 0 or was_active.total_time_us != 0) {
        return k_ra8_err_invalid_arg;
    }

    const err = internalClosedStay(k_ra8_power_profile_region_active, k_pp_post_reset_us);
    if (err != k_ra8_ok) return err;

    const fresh = &s_profiler.stats.regions[k_ra8_power_profile_region_active];
    const clean = (fresh.entries == 1) and (fresh.exits == 1) and
        (fresh.total_time_us == k_pp_post_reset_us);
    return if (clean) k_ra8_ok else k_ra8_err_invalid_arg;
}

pub fn main() void {
    core.log.init();
    const bringup_cfg = BringupCfg{ .console_baud = k_pp_console_baud };
    var bringup_out = BringupOut{};
    const bringup_err = board.bringup.run(&bringup_cfg, &bringup_out);
    _ = board.console_stream.open(@ptrCast(&s_uart));
    _ = io.abi.ra8_io_log_attach(&s_uart);
    internalPrint("power_profile_stats_demo: boot\r\n");
    if (bringup_err != k_ra8_ok) {
        internalPrint("power_profile_stats_demo: bringup FAIL\r\n");
        _ = hal.abi.ra8_sci_flush(k_pp_uart_chan);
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
    _ = hal.abi.ra8_sci_flush(k_pp_uart_chan);
    while (true) {}
}
