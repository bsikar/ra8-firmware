//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MIPI DSI-2 host lifecycle (RA8FW-645): init, deinit and module-stop
//! entry/exit, the last part of ra8_mipi_dsi. Registers, module stop and
//! logging go through a `dsi` ops value so host tests can use a fake
//! register file; driver state goes through `State` pointers.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;
pub const null_ptr: u16 = 0x504;

pub const off_txsetr: u16 = 0x100;
const off_ulpssetr: u16 = 0x108;
pub const off_rstcr: u16 = 0x110;
pub const off_dsisetr: u16 = 0x120;
pub const off_rxscr: u16 = 0x204;
const off_presptobtasetr: u16 = 0x210;
pub const off_presptolpsetr: u16 = 0x214;
const off_presptohssetr: u16 = 0x218;
pub const off_hstxtosetr: u16 = 0x2E0;
pub const off_lrxhtosetr: u16 = 0x2E4;
const off_tatosetr: u16 = 0x2E8;
pub const off_ferrscr: u16 = 0x304;
pub const off_clstptsetr: u16 = 0x314;
const off_lptrnstsetr: u16 = 0x318;
pub const off_plscr: u16 = 0x324;
pub const off_vmscr: u16 = 0x414;
pub const off_sqch0scr: u16 = 0x5D4;
pub const off_sqch1scr: u16 = 0x614;

pub const rstcr_swrst: u32 = 1 << 0;
const txset_lane2: u32 = 1 << 0;
const txset_clen: u32 = 1 << 8;
const txset_dlen: u32 = 1 << 9;
pub const dsisetr_mrpsz_mask: u32 = 0xFFFF;
const dsisetr_eccen: u32 = 1 << 16;
pub const dsisetr_vc_crc_shift: u5 = 20;
pub const dsisetr_vc_crc_mask: u32 = 0x00F0_0000;
const dsisetr_scren: u32 = 1 << 29;
const dsisetr_extemd: u32 = 1 << 30;
const dsisetr_eotpen: u32 = 1 << 31;
pub const clkstpt_shift: u5 = 2;
pub const clkstpt_mask: u32 = 0xFFC;
pub const clkbfht_shift: u5 = 16;
pub const clkbfht_mask: u32 = 0xFF << 16;
pub const clkkpt_shift: u5 = 24;
pub const clkkpt_mask: u32 = 0xFF << 24;
pub const golpbkt_mask: u32 = 0x3FF;
pub const sqch_clear_all: u32 = 0x7D09_0110;
pub const vmsr_clear_all: u32 = 0x00D0_0111;
pub const rxsr_clear_all: u32 = 0x57F7_E507;
pub const ferrsr_clear_all: u32 = 0x001F_0007;
pub const plsr_clear_all: u32 = 0x3F00_3000;

pub const lanes_1: u8 = 1;
pub const lanes_2: u8 = 2;
const clock_continuous: u8 = 1;

/// Mirrors `ra8_mipi_dsi_timing_t`.
pub const Timing = extern struct {
    clock_stop_time: u16 = 0,
    clock_beforehand_time: u8 = 0,
    clock_keep_time: u8 = 0,
    go_lp_and_back: u16 = 0,
};

/// Mirrors `ra8_mipi_dsi_timeouts_t`.
pub const Timeouts = extern struct {
    hs_tx_timeout: u32 = 0,
    lp_rx_host_timeout: u32 = 0,
    turnaround_timeout: u32 = 0,
    bta_timeout: u32 = 0,
    lp_rw_timeout: u32 = 0,
    hs_rw_timeout: u32 = 0,
};

/// Mirrors `ra8_mipi_dsi_config_t`; enums and bools are carried as their
/// u8 storage so out-of-range values reach validation unchanged.
pub const Config = extern struct {
    lane_count: u8 = 0,
    clock_mode: u8 = 0,
    max_return_packet_size: u16 = 0,
    ulps_wakeup_period: u8 = 0,
    ecc_check_enable: u8 = 0,
    eotp_enable: u8 = 0,
    scramble_enable: u8 = 0,
    tearing_detect_enable: u8 = 0,
    crc_check_vc_mask: u8 = 0,
    timing: Timing = .{},
    timeouts: Timeouts = .{},
};

comptime {
    if (@sizeOf(Config) != 40) @compileError("Config must match ra8_mipi_dsi_config_t (40 B)");
    if (@offsetOf(Config, "timing") != 10) @compileError("timing offset");
    if (@offsetOf(Config, "timeouts") != 16) @compileError("timeouts offset");
}

/// Driver state shared with ra8_mipi_dsi_dispatch and the lane controls.
pub const State = struct {
    initialized: *bool,
    continuous_clock: *bool,
    clock_ulps: *bool,
    data_ulps: *bool,
    event_fn: *?*const anyopaque,
    event_ctx: *?*anyopaque,
    rx_buffer: *?[*]u8,
    rx_len: *u16,

    fn clear(st: State) void {
        st.event_fn.* = null;
        st.event_ctx.* = null;
        st.rx_buffer.* = null;
        st.rx_len.* = 0;
        st.clock_ulps.* = false;
        st.data_ulps.* = false;
    }
};

pub fn validateCfg(cfg: *const Config) u16 {
    if (cfg.lane_count != lanes_1 and cfg.lane_count != lanes_2) return invalid_arg;
    return ok;
}

fn makeTxsetr(cfg: *const Config) u32 {
    var v: u32 = txset_clen | txset_dlen;
    if (cfg.lane_count == lanes_2) v |= txset_lane2;
    return v;
}

fn makeDsisetr(cfg: *const Config) u32 {
    var v: u32 = @as(u32, cfg.max_return_packet_size) & dsisetr_mrpsz_mask;
    if (cfg.ecc_check_enable != 0) v |= dsisetr_eccen;
    if (cfg.eotp_enable != 0) v |= dsisetr_eotpen;
    if (cfg.scramble_enable != 0) v |= dsisetr_scren;
    if (cfg.tearing_detect_enable != 0) v |= dsisetr_extemd;
    v |= (@as(u32, cfg.crc_check_vc_mask) << dsisetr_vc_crc_shift) & dsisetr_vc_crc_mask;
    return v;
}

fn makeClstptsetr(t: Timing) u32 {
    return ((@as(u32, t.clock_stop_time) << clkstpt_shift) & clkstpt_mask) |
        ((@as(u32, t.clock_beforehand_time) << clkbfht_shift) & clkbfht_mask) |
        ((@as(u32, t.clock_keep_time) << clkkpt_shift) & clkkpt_mask);
}

pub fn clearAllStatus(dsi: anytype) void {
    dsi.write32(off_sqch0scr, sqch_clear_all);
    dsi.write32(off_sqch1scr, sqch_clear_all);
    dsi.write32(off_vmscr, vmsr_clear_all);
    dsi.write32(off_rxscr, rxsr_clear_all);
    dsi.write32(off_ferrscr, ferrsr_clear_all);
    dsi.write32(off_plscr, plsr_clear_all);
}

pub fn programLink(dsi: anytype, cfg: *const Config) void {
    dsi.write32(off_rstcr, rstcr_swrst);
    dsi.write32(off_rstcr, 0);
    dsi.write32(off_txsetr, makeTxsetr(cfg));
    dsi.write32(off_ulpssetr, @as(u32, cfg.ulps_wakeup_period));
    dsi.write32(off_dsisetr, makeDsisetr(cfg));
    dsi.write32(off_clstptsetr, makeClstptsetr(cfg.timing));
    dsi.write32(off_lptrnstsetr, @as(u32, cfg.timing.go_lp_and_back) & golpbkt_mask);
}

pub fn programTimeouts(dsi: anytype, cfg: *const Config) void {
    const t = cfg.timeouts;
    dsi.write32(off_presptobtasetr, t.bta_timeout);
    dsi.write32(off_presptolpsetr, t.lp_rw_timeout);
    dsi.write32(off_presptohssetr, t.hs_rw_timeout);
    dsi.write32(off_hstxtosetr, t.hs_tx_timeout);
    dsi.write32(off_lrxhtosetr, t.lp_rx_host_timeout);
    dsi.write32(off_tatosetr, t.turnaround_timeout);
}

/// ra8_mipi_dsi_init: validate, ungate, program link/timeouts, clear status.
pub fn init(dsi: anytype, st: State, cfg_opt: ?*const Config) u16 {
    const cfg = cfg_opt orelse {
        dsi.err("cfg must not be nullptr");
        return null_ptr;
    };
    const cfg_err = validateCfg(cfg);
    if (cfg_err != ok) {
        dsi.errVal("mipi_dsi_init: cfg invalid", cfg_err);
        return cfg_err;
    }
    const mst_err = dsi.mstpEnable();
    if (mst_err != ok) {
        dsi.errVal("mipi_dsi_init: mstp enable", mst_err);
        return mst_err;
    }
    programLink(dsi, cfg);
    programTimeouts(dsi, cfg);
    clearAllStatus(dsi);
    st.clear();
    st.continuous_clock.* = cfg.clock_mode == clock_continuous;
    st.initialized.* = true;
    dsi.info("mipi_dsi_init done");
    return ok;
}

/// ra8_mipi_dsi_deinit: reset the IP, drop callbacks, gate the module.
pub fn deinit(dsi: anytype, st: State) u16 {
    if (!st.initialized.*) return ok;
    dsi.write32(off_rstcr, rstcr_swrst);
    st.clear();
    st.continuous_clock.* = false;
    const err = dsi.mstpDisable();
    if (err == ok) st.initialized.* = false;
    return err;
}

pub fn enterStop(dsi: anytype, st: State) u16 {
    if (!st.initialized.*) return invalid_state;
    const err = dsi.mstpDisable();
    if (err == ok) st.initialized.* = false;
    return err;
}

pub fn exitStop(dsi: anytype, st: State) u16 {
    if (st.initialized.*) return invalid_state;
    const err = dsi.mstpEnable();
    if (err == ok) st.initialized.* = true;
    return err;
}

const std = @import("std");
const lc = @This();

const Fake = struct {
    regs: [0x620 / 4]u32 = @splat(0),
    rstcr_writes: [4]u32 = .{ 0, 0, 0, 0 },
    rstcr_count: u8 = 0,
    mstp_rc: u16 = 0,
    mstp_on: bool = false,
    errs: u8 = 0,
    last_err: u16 = 0,
    infos: u8 = 0,

    pub fn write32(f: *Fake, off: u16, value: u32) void {
        if (off == lc.off_rstcr and f.rstcr_count < f.rstcr_writes.len) {
            f.rstcr_writes[f.rstcr_count] = value;
            f.rstcr_count += 1;
        }
        f.regs[off / 4] = value;
    }
    pub fn reg(f: *const Fake, off: u16) u32 {
        return f.regs[off / 4];
    }
    pub fn err(f: *Fake, _: [:0]const u8) void {
        f.errs += 1;
    }
    pub fn errVal(f: *Fake, _: [:0]const u8, code: u16) void {
        f.errs += 1;
        f.last_err = code;
    }
    pub fn info(f: *Fake, _: [:0]const u8) void {
        f.infos += 1;
    }
    pub fn mstpEnable(f: *Fake) u16 {
        f.mstp_on = f.mstp_rc == 0;
        return f.mstp_rc;
    }
    pub fn mstpDisable(f: *Fake) u16 {
        if (f.mstp_rc == 0) f.mstp_on = false;
        return f.mstp_rc;
    }
};

const Vars = struct {
    initialized: bool = false,
    continuous: bool = false,
    clock_ulps: bool = true,
    data_ulps: bool = true,
    event_fn: ?*const anyopaque = null,
    event_ctx: ?*anyopaque = null,
    rx_buffer: ?[*]u8 = null,
    rx_len: u16 = 0,

    fn state(v: *Vars) lc.State {
        return .{
            .initialized = &v.initialized,
            .continuous_clock = &v.continuous,
            .clock_ulps = &v.clock_ulps,
            .data_ulps = &v.data_ulps,
            .event_fn = &v.event_fn,
            .event_ctx = &v.event_ctx,
            .rx_buffer = &v.rx_buffer,
            .rx_len = &v.rx_len,
        };
    }
};

var marker: u8 = 0;
var rx_store: [4]u8 = .{ 0, 0, 0, 0 };

fn sampleCfg() lc.Config {
    return .{
        .lane_count = lc.lanes_2,
        .clock_mode = lc.clock_continuous,
        .max_return_packet_size = 0x1_2345 & 0xFFFF,
        .ulps_wakeup_period = 0x5A,
        .ecc_check_enable = 1,
        .eotp_enable = 1,
        .scramble_enable = 0,
        .tearing_detect_enable = 1,
        .crc_check_vc_mask = 0x1B,
        .timing = .{ .clock_stop_time = 0x7FF, .clock_beforehand_time = 0x12, .clock_keep_time = 0x34, .go_lp_and_back = 0x7FF },
        .timeouts = .{ .hs_tx_timeout = 1, .lp_rx_host_timeout = 2, .turnaround_timeout = 3, .bta_timeout = 4, .lp_rw_timeout = 5, .hs_rw_timeout = 6 },
    };
}

test "Config mirrors ra8_mipi_dsi_config_t layout" {
    try std.testing.expectEqual(@as(usize, 40), @sizeOf(lc.Config));
    try std.testing.expectEqual(@as(usize, 2), @offsetOf(lc.Config, "max_return_packet_size"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(lc.Config, "ulps_wakeup_period"));
    try std.testing.expectEqual(@as(usize, 9), @offsetOf(lc.Config, "crc_check_vc_mask"));
    try std.testing.expectEqual(@as(usize, 6), @sizeOf(lc.Timing));
    try std.testing.expectEqual(@as(usize, 12), @offsetOf(lc.Timeouts, "bta_timeout"));
}

test "validateCfg accepts one or two lanes only" {
    var cfg = sampleCfg();
    try std.testing.expectEqual(lc.ok, lc.validateCfg(&cfg));
    cfg.lane_count = lc.lanes_1;
    try std.testing.expectEqual(lc.ok, lc.validateCfg(&cfg));
    for ([_]u8{ 0, 3, 0xFF }) |n| {
        cfg.lane_count = n;
        try std.testing.expectEqual(lc.invalid_arg, lc.validateCfg(&cfg));
    }
}

test "TXSETR and DSISETR encode the config fields" {
    var cfg = sampleCfg();
    try std.testing.expectEqual(lc.txset_clen | lc.txset_dlen | lc.txset_lane2, lc.makeTxsetr(&cfg));
    try std.testing.expectEqual(@as(u32, 0x00B0_2345) | lc.dsisetr_eotpen | lc.dsisetr_extemd | lc.dsisetr_eccen, lc.makeDsisetr(&cfg));
    cfg.lane_count = lc.lanes_1;
    cfg.ecc_check_enable = 0;
    cfg.eotp_enable = 0;
    cfg.tearing_detect_enable = 0;
    cfg.scramble_enable = 2;
    cfg.crc_check_vc_mask = 0;
    try std.testing.expectEqual(lc.txset_clen | lc.txset_dlen, lc.makeTxsetr(&cfg));
    try std.testing.expectEqual(@as(u32, 0x2345) | lc.dsisetr_scren, lc.makeDsisetr(&cfg));
}

test "CLSTPTSETR masks each timing field" {
    const t = sampleCfg().timing;
    try std.testing.expectEqual(@as(u32, 0x3412_0FFC), lc.makeClstptsetr(t));
}

test "init rejects null and bad config without touching hardware" {
    var f = Fake{};
    var v = Vars{};
    try std.testing.expectEqual(lc.null_ptr, lc.init(&f, v.state(), null));
    var cfg = sampleCfg();
    cfg.lane_count = 4;
    try std.testing.expectEqual(lc.invalid_arg, lc.init(&f, v.state(), &cfg));
    try std.testing.expectEqual(lc.invalid_arg, f.last_err);
    f.mstp_rc = 0x201;
    cfg.lane_count = 1;
    try std.testing.expectEqual(@as(u16, 0x201), lc.init(&f, v.state(), &cfg));
    try std.testing.expectEqual(@as(u8, 3), f.errs);
    try std.testing.expectEqual(@as(u8, 0), f.rstcr_count);
    try std.testing.expect(!v.initialized);
}

test "init programs link, timeouts and clears status" {
    var f = Fake{};
    var v = Vars{ .event_fn = &marker, .event_ctx = &marker, .rx_buffer = &rx_store, .rx_len = 4 };
    const cfg = sampleCfg();
    try std.testing.expectEqual(lc.ok, lc.init(&f, v.state(), &cfg));
    try std.testing.expectEqual(@as(u8, 2), f.rstcr_count);
    try std.testing.expectEqual(lc.rstcr_swrst, f.rstcr_writes[0]);
    try std.testing.expectEqual(@as(u32, 0), f.rstcr_writes[1]);
    try std.testing.expectEqual(@as(u32, 0x5A), f.reg(lc.off_ulpssetr));
    try std.testing.expectEqual(@as(u32, 0x3FF), f.reg(lc.off_lptrnstsetr));
    try std.testing.expectEqual(@as(u32, 4), f.reg(lc.off_presptobtasetr));
    try std.testing.expectEqual(@as(u32, 6), f.reg(lc.off_presptohssetr));
    try std.testing.expectEqual(@as(u32, 3), f.reg(lc.off_tatosetr));
    try std.testing.expectEqual(lc.sqch_clear_all, f.reg(lc.off_sqch1scr));
    try std.testing.expectEqual(lc.plsr_clear_all, f.reg(lc.off_plscr));
    try std.testing.expect(v.initialized and v.continuous and !v.clock_ulps and !v.data_ulps);
    try std.testing.expect(v.event_fn == null and v.event_ctx == null and v.rx_buffer == null);
    try std.testing.expectEqual(@as(u16, 0), v.rx_len);
    try std.testing.expectEqual(@as(u8, 1), f.infos);
}

test "deinit resets, clears state and keeps init on mstp failure" {
    var f = Fake{};
    var v = Vars{};
    try std.testing.expectEqual(lc.ok, lc.deinit(&f, v.state()));
    try std.testing.expectEqual(@as(u8, 0), f.rstcr_count);
    v = .{ .initialized = true, .continuous = true, .event_fn = &marker, .rx_buffer = &rx_store, .rx_len = 4 };
    f.mstp_rc = 0x201;
    try std.testing.expectEqual(@as(u16, 0x201), lc.deinit(&f, v.state()));
    try std.testing.expect(v.initialized and !v.continuous and v.event_fn == null and v.rx_len == 0);
    f.mstp_rc = 0;
    try std.testing.expectEqual(lc.ok, lc.deinit(&f, v.state()));
    try std.testing.expect(!v.initialized);
    try std.testing.expectEqual(lc.rstcr_swrst, f.rstcr_writes[0]);
}

test "enterStop and exitStop gate on the initialized flag" {
    var f = Fake{};
    var v = Vars{};
    try std.testing.expectEqual(lc.invalid_state, lc.enterStop(&f, v.state()));
    try std.testing.expectEqual(lc.ok, lc.exitStop(&f, v.state()));
    try std.testing.expect(v.initialized and f.mstp_on);
    try std.testing.expectEqual(lc.invalid_state, lc.exitStop(&f, v.state()));
    f.mstp_rc = 0x201;
    try std.testing.expectEqual(@as(u16, 0x201), lc.enterStop(&f, v.state()));
    try std.testing.expect(v.initialized);
    f.mstp_rc = 0;
    try std.testing.expectEqual(lc.ok, lc.enterStop(&f, v.state()));
    try std.testing.expect(!v.initialized);
}
