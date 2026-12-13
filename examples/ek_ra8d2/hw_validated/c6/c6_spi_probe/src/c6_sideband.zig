//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pmod1 side-band sampling, wire test, pull-up contest, chip-select hunt.

const con = @import("c6_console.zig");

pub const k_c6_sb_count: usize = 4;
const k_c6_wire_count: usize = 5;
const k_c6_probe_cs_hold_ms: u32 = 2;
const k_c6_probe_settle_ms: u32 = 20;
const k_c6_probe_pull_samples: u8 = 8;
const k_c6_probe_pull_settle_ms: u32 = 5;
pub const k_c6_probe_min_votes: u32 = 2;

const k_ra8_ok: u16 = 0;
const k_ra8_err_null_ptr: u16 = 0x504;
const k_ra8_level_low: u8 = 0;
const k_ra8_level_high: u8 = 1;
const k_ra8_pull_none: u8 = 0;
const k_ra8_pull_up: u8 = 1;

const k_c6_wire_floating: u8 = 0;
const k_c6_wire_low_side: u8 = 1;
const k_c6_wire_high_side: u8 = 2;
const k_c6_wire_odd: u8 = 3;

pub const C6SidebandSample = extern struct {
    level: [k_c6_sb_count]u8 = @splat(0),
};

pub const C6ProbeStats = extern struct {
    attempts: u32 = 0,
    idle_frames: u32 = 0,
    data_frames: u32 = 0,
    bad_csum_frames: u32 = 0,
    hs_vote: [k_c6_sb_count]u32 = @splat(0),
    dr_vote: [k_c6_sb_count]u32 = @splat(0),
    ever_high: [k_c6_sb_count]u8 = @splat(0),
    ever_low: [k_c6_sb_count]u8 = @splat(0),
    pull_low: [k_c6_sb_count]u8 = @splat(0),
    pull_samples: u8 = 0,
};

pub const Ra8PinInterface = extern struct {
    output_init: *const fn (?*anyopaque, u16, u8) callconv(.c) u16,
    input_init: *const fn (?*anyopaque, u16, u8) callconv(.c) u16,
    write: *const fn (?*anyopaque, u16, u8) callconv(.c) u16,
    read: *const fn (?*anyopaque, u16, *u8) callconv(.c) u16,
    toggle: *const fn (?*anyopaque, u16) callconv(.c) u16,
    release: *const fn (?*anyopaque, u16) callconv(.c) u16,
    ctx: ?*anyopaque,
};

extern fn ra8_pin_interface_default() callconv(.c) *const Ra8PinInterface;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

const k_c6_sideband_pin = [k_c6_sb_count]u16{ 0x0006, 0x0402, 0x040C, 0x040D };
const k_c6_sideband_label = [k_c6_sb_count + 1][*:0]const u8{ "P006", "P402", "P412", "P413", "unresolved" };
const k_c6_wire_pin = [k_c6_wire_count]u16{ 0x0800, 0x0801, 0x0802, 0x0803, 0x0804 };
const k_c6_wire_label = [k_c6_wire_count + 1][*:0]const u8{
    "P800(J26-1 in UART mux)",
    "P801(J26-2)",
    "P802(J26-3)",
    "P803(J26-4 in SPI mux)",
    "P804(J26-1 in SPI mux)",
    "none",
};

pub export fn c6_probe_sideband_init() callconv(.c) u16 {
    const pins = ra8_pin_interface_default();
    for (k_c6_sideband_pin) |p| {
        const err = pins.input_init(pins.ctx, p, k_ra8_pull_none);
        if (err != k_ra8_ok) return err;
    }
    return k_ra8_ok;
}

pub export fn c6_probe_sample_sideband(out_opt: ?*C6SidebandSample) callconv(.c) void {
    const out = out_opt orelse return;
    const pins = ra8_pin_interface_default();
    for (k_c6_sideband_pin, 0..) |p, i| {
        var level: u8 = k_ra8_level_low;
        if (pins.read(pins.ctx, p, &level) != k_ra8_ok) level = k_ra8_level_low;
        out.level[i] = if (level == k_ra8_level_high) 1 else 0;
    }
}

pub export fn c6_probe_sideband_name(idx: u8) callconv(.c) [*:0]const u8 {
    const safe: usize = if (idx < k_c6_sb_count) idx else k_c6_sb_count;
    return k_c6_sideband_label[safe];
}

pub export fn c6_probe_print_sideband(label: [*:0]const u8, s_opt: ?*const C6SidebandSample) callconv(.c) void {
    const s = s_opt orelse return;
    con.c6_probe_puts(label);
    for (0..k_c6_sb_count) |i| {
        con.c6_probe_puts(" ");
        con.c6_probe_puts(c6_probe_sideband_name(@intCast(i)));
        con.c6_probe_puts("=");
        con.c6_probe_put_u32(s.level[i]);
    }
    con.c6_probe_puts("\r\n");
}

pub export fn c6_probe_vote(
    pre_opt: ?*const C6SidebandSample,
    mid_opt: ?*const C6SidebandSample,
    post_opt: ?*const C6SidebandSample,
    st_opt: ?*C6ProbeStats,
) callconv(.c) void {
    const pre = pre_opt orelse return;
    const mid = mid_opt orelse return;
    const post = post_opt orelse return;
    const st = st_opt orelse return;
    for (0..k_c6_sb_count) |i| {
        if (pre.level[i] != 0 and mid.level[i] == 0) st.hs_vote[i] +%= 1;
        if (pre.level[i] != 0 and post.level[i] == 0) st.dr_vote[i] +%= 1;
        if (pre.level[i] != 0 or mid.level[i] != 0 or post.level[i] != 0) st.ever_high[i] = 1;
        if (pre.level[i] == 0 or mid.level[i] == 0 or post.level[i] == 0) st.ever_low[i] = 1;
    }
}

pub export fn c6_probe_best(votes_opt: ?[*]const u32, ignore: u8, min_votes: u32) callconv(.c) u8 {
    const votes = votes_opt orelse return @intCast(k_c6_sb_count);
    if (min_votes == 0) return @intCast(k_c6_sb_count);
    var best: u8 = @intCast(k_c6_sb_count);
    var best_score: u32 = 0;
    var tied: u8 = 0;
    for (0..k_c6_sb_count) |i| {
        if (i == ignore or votes[i] < min_votes) continue;
        if (votes[i] > best_score) {
            best_score = votes[i];
            best = @intCast(i);
            tied = 0;
        } else if (votes[i] == best_score) {
            tied +%= 1;
        }
    }
    return if (tied == 0) best else @intCast(k_c6_sb_count);
}

fn internalPullRead(pins: *const Ra8PinInterface, pin: u16, out_low: *u8) u16 {
    var err = pins.release(pins.ctx, pin);
    if (err == k_ra8_ok) err = pins.input_init(pins.ctx, pin, k_ra8_pull_up);
    var low: u8 = 0;
    if (err == k_ra8_ok) {
        ra8_delay_ms(k_c6_probe_pull_settle_ms);
        for (0..k_c6_probe_pull_samples) |_| {
            var level: u8 = k_ra8_level_high;
            err = pins.read(pins.ctx, pin, &level);
            if (err != k_ra8_ok) break;
            if (level == k_ra8_level_low) low += 1;
            ra8_delay_ms(k_c6_probe_pull_settle_ms);
        }
    }
    const released = pins.release(pins.ctx, pin);
    const restored = pins.input_init(pins.ctx, pin, k_ra8_pull_none);
    if (err == k_ra8_ok) err = if (released != k_ra8_ok) released else restored;
    out_low.* = low;
    return err;
}

pub export fn c6_probe_pull_contest(st_opt: ?*C6ProbeStats) callconv(.c) u16 {
    const st = st_opt orelse return k_ra8_err_null_ptr;
    const pins = ra8_pin_interface_default();
    for (0..k_c6_sb_count) |i| {
        var low: u8 = 0;
        const err = internalPullRead(pins, k_c6_sideband_pin[i], &low);
        if (err != k_ra8_ok) return err;
        st.pull_low[i] = low;
        con.c6_probe_puts("c6_probe: pull-up ");
        con.c6_probe_puts(c6_probe_sideband_name(@intCast(i)));
        con.c6_probe_puts(" low=");
        con.c6_probe_put_u32(low);
        con.c6_probe_puts("/");
        con.c6_probe_put_u32(k_c6_probe_pull_samples);
        con.c6_probe_puts(if (low >= k_c6_probe_pull_samples) " SUNK: driven low off-chip\r\n" else " follows the pull-up\r\n");
    }
    st.pull_samples = k_c6_probe_pull_samples;
    return k_ra8_ok;
}

pub export fn c6_probe_sunk_pin(st_opt: ?*const C6ProbeStats, ignore: u8) callconv(.c) u8 {
    const st = st_opt orelse return @intCast(k_c6_sb_count);
    if (st.pull_samples == 0) return @intCast(k_c6_sb_count);
    var found: u8 = @intCast(k_c6_sb_count);
    var sunk: u8 = 0;
    for (0..k_c6_sb_count) |i| {
        if (i == ignore or st.pull_low[i] < st.pull_samples) continue;
        if (sunk == 0) found = @intCast(i);
        sunk +%= 1;
    }
    return if (sunk == 1) found else @intCast(k_c6_sb_count);
}

pub export fn c6_probe_resolve_map(st_opt: ?*const C6ProbeStats, hs_opt: ?*u8, dr_opt: ?*u8) callconv(.c) void {
    const st = st_opt orelse return;
    const hs_idx = hs_opt orelse return;
    const dr_idx = dr_opt orelse return;
    const hs = c6_probe_best(&st.hs_vote, @intCast(k_c6_sb_count), k_c6_probe_min_votes);
    var dr = c6_probe_sunk_pin(st, hs);
    if (dr == k_c6_sb_count) dr = c6_probe_best(&st.dr_vote, hs, k_c6_probe_min_votes);
    hs_idx.* = hs;
    dr_idx.* = dr;
}

fn internalKickNet(pins: *const Ra8PinInterface, pin: u16, level: u8, out_level: *u8) u16 {
    var err = pins.output_init(pins.ctx, pin, level);
    if (err != k_ra8_ok) return err;
    ra8_delay_ms(k_c6_probe_cs_hold_ms);
    err = pins.release(pins.ctx, pin);
    if (err != k_ra8_ok) return err;
    err = pins.input_init(pins.ctx, pin, k_ra8_pull_none);
    if (err != k_ra8_ok) return err;
    ra8_delay_ms(k_c6_probe_cs_hold_ms);
    var sampled: u8 = k_ra8_level_low;
    err = pins.read(pins.ctx, pin, &sampled);
    if (err != k_ra8_ok) {
        _ = pins.release(pins.ctx, pin);
        return err;
    }
    out_level.* = if (sampled == k_ra8_level_high) 1 else 0;
    return pins.release(pins.ctx, pin);
}

pub export fn c6_probe_wire_kind(after_high: u8, after_low: u8) callconv(.c) u8 {
    if (after_high != 0 and after_low == 0) return k_c6_wire_floating;
    if (after_high == 0 and after_low == 0) return k_c6_wire_low_side;
    if (after_high != 0 and after_low != 0) return k_c6_wire_high_side;
    return k_c6_wire_odd;
}

pub export fn c6_probe_wire_test() callconv(.c) void {
    const k_kind_name = [_][*:0]const u8{
        "floating(no termination)",
        "low-side(pull-down or driven low)",
        "high-side(pull-up or driven high)",
        "inconsistent",
    };
    const pins = ra8_pin_interface_default();
    for (0..k_c6_wire_count) |i| {
        var after_high: u8 = 0;
        var after_low: u8 = 0;
        const e_high = internalKickNet(pins, k_c6_wire_pin[i], k_ra8_level_high, &after_high);
        const e_low = internalKickNet(pins, k_c6_wire_pin[i], k_ra8_level_low, &after_low);
        con.c6_probe_puts("c6_probe: wire ");
        con.c6_probe_puts(k_c6_wire_label[i]);
        if (e_high != k_ra8_ok or e_low != k_ra8_ok) {
            con.c6_probe_puts(" test failed\r\n");
            continue;
        }
        con.c6_probe_puts(" hi->");
        con.c6_probe_put_u32(after_high);
        con.c6_probe_puts(" lo->");
        con.c6_probe_put_u32(after_low);
        con.c6_probe_puts(" ");
        con.c6_probe_puts(k_kind_name[c6_probe_wire_kind(after_high, after_low)]);
        con.c6_probe_puts("\r\n");
    }
}

fn internalCsTry(idx: usize, st: *C6ProbeStats) bool {
    const pins = ra8_pin_interface_default();
    const pin = k_c6_wire_pin[idx];
    if (pins.output_init(pins.ctx, pin, k_ra8_level_high) != k_ra8_ok) return false;
    ra8_delay_ms(k_c6_probe_settle_ms);
    var idle = C6SidebandSample{};
    c6_probe_sample_sideband(&idle);

    _ = pins.write(pins.ctx, pin, k_ra8_level_low);
    ra8_delay_ms(k_c6_probe_cs_hold_ms);
    var asserted = C6SidebandSample{};
    c6_probe_sample_sideband(&asserted);

    _ = pins.write(pins.ctx, pin, k_ra8_level_high);
    ra8_delay_ms(k_c6_probe_settle_ms);
    _ = pins.release(pins.ctx, pin);

    var answered = false;
    for (0..k_c6_sb_count) |i| {
        if (idle.level[i] != 0 and asserted.level[i] == 0) {
            st.hs_vote[i] +%= 1;
            answered = true;
        }
    }
    con.c6_probe_puts("c6_probe: cs-hunt ");
    con.c6_probe_puts(k_c6_wire_label[idx]);
    c6_probe_print_sideband(if (answered) " ANSWERED, asserted" else " no response, asserted", &asserted);
    return answered;
}

pub export fn c6_probe_cs_hunt(st_opt: ?*C6ProbeStats) callconv(.c) u8 {
    const st = st_opt orelse return @intCast(k_c6_wire_count);
    var found: u8 = @intCast(k_c6_wire_count);
    for (0..k_c6_wire_count) |i| {
        if (internalCsTry(i, st) and found == k_c6_wire_count) found = @intCast(i);
    }
    con.c6_probe_puts("c6_probe: cs-hunt result ");
    con.c6_probe_puts(k_c6_wire_label[found]);
    con.c6_probe_puts("\r\n");
    return found;
}
