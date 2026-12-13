// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: modem_at_demo decision logic + real ra8_modem_at run.
//! Mirrors examples/ek_ra8d2/hw_pending/modem_at_demo/src/main.c.

const std = @import("std");
const c = @import("c");

const k_modem_val_multi_digit: u32 = 123;
const k_modem_val_single_digit: u32 = 7;
const k_modem_line_cap: usize = 128;
const k_modem_capture_cap: usize = 64;

const k_t_csq_min_bars: u32 = 5;
const k_t_csq_max: u32 = 31;
const k_t_csq_unknown: u32 = 99;

const k_t_creg_not_registered: u32 = 0;
const k_t_creg_home: u32 = 1;
const k_t_creg_searching: u32 = 2;
const k_t_creg_denied: u32 = 3;
const k_t_creg_unknown: u32 = 4;
const k_t_creg_roaming: u32 = 5;

const k_t_cgatt_detached: u32 = 0;
const k_t_cgatt_attached: u32 = 1;

const k_t_scan_max: u32 = 64;
const k_t_dec_base: u32 = 10;

fn modemCregRegistered(stat: u32) bool {
    return (stat == k_t_creg_home) or (stat == k_t_creg_roaming);
}

fn modemSignalValid(rssi: u32) bool {
    return (rssi != k_t_csq_unknown) and (rssi >= k_t_csq_min_bars);
}

fn modemStepPassed(is_cme_probe: bool, err: c.ra8_err_t) bool {
    return (is_cme_probe and (err == c.k_ra8_err_hw_error)) or
        ((!is_cme_probe) and (err == c.k_ra8_ok));
}

fn modemRunOk(sim_ready: bool, signal_ok: bool, registered: bool, attached: bool, cme_ok: bool) bool {
    return sim_ready and signal_ok and registered and attached and cme_ok;
}

fn modemParseFirstUint(line: [*c]const u8, out: ?*u32) bool {
    if (line == null or out == null) {
        return false;
    }
    var i: u32 = 0;
    while (i < k_t_scan_max and line[i] != 0 and line[i] != ':') {
        i += 1;
    }
    if (i >= k_t_scan_max or line[i] != ':') {
        return false;
    }
    i += 1;
    while (i < k_t_scan_max and line[i] == ' ') {
        i += 1;
    }
    if (i >= k_t_scan_max or line[i] < '0' or line[i] > '9') {
        return false;
    }
    var v: u32 = 0;
    while (i < k_t_scan_max and line[i] >= '0' and line[i] <= '9') {
        v = (v * k_t_dec_base) + (line[i] - '0');
        i += 1;
    }
    out.?.* = v;
    return true;
}

fn modemParseLastUint(line: [*c]const u8, out: ?*u32) bool {
    if (line == null or out == null) {
        return false;
    }
    var found = false;
    var v: u32 = 0;
    var i: u32 = 0;
    while (i < k_t_scan_max and line[i] != 0) {
        if (line[i] >= '0' and line[i] <= '9') {
            v = 0;
            while (i < k_t_scan_max and line[i] >= '0' and line[i] <= '9') {
                v = (v * k_t_dec_base) + (line[i] - '0');
                i += 1;
            }
            found = true;
        } else {
            i += 1;
        }
    }
    if (found) {
        out.?.* = v;
    }
    return found;
}

fn modemLineContains(line: [*c]const u8, needle: [*c]const u8) bool {
    if (line == null or needle == null) {
        return false;
    }
    var i: u32 = 0;
    while (i < k_t_scan_max and line[i] != 0) : (i += 1) {
        var j: u32 = 0;
        while (j < k_t_scan_max and needle[j] != 0 and line[i + j] == needle[j]) {
            j += 1;
        }
        if (needle[j] == 0) {
            return true;
        }
    }
    return false;
}

// MC/DC: Decision `(stat == 1) || (stat == 5)` (2 conditions, OR, N+1 = 3 vectors).
test "modem_at_demo: creg registered MC/DC" {
    _ = k_t_csq_max;
    try std.testing.expect(!modemCregRegistered(k_t_creg_not_registered));
    try std.testing.expect(modemCregRegistered(k_t_creg_home));
    try std.testing.expect(modemCregRegistered(k_t_creg_roaming));
    try std.testing.expect(!modemCregRegistered(k_t_creg_searching));
    try std.testing.expect(!modemCregRegistered(k_t_creg_denied));
    try std.testing.expect(!modemCregRegistered(k_t_creg_unknown));
}

// MC/DC: Decision `(rssi != 99) && (rssi >= 5)` (2 conditions, AND, N+1 = 3 vectors).
test "modem_at_demo: signal valid MC/DC" {
    try std.testing.expect(modemSignalValid(17));
    try std.testing.expect(!modemSignalValid(k_t_csq_unknown));
    try std.testing.expect(!modemSignalValid(2));
    try std.testing.expect(modemSignalValid(k_t_csq_min_bars));
}

// MC/DC: Decision `(P && (err==hw_error)) || (!P && (err==ok))` (4 vectors).
test "modem_at_demo: step passed MC/DC" {
    try std.testing.expect(modemStepPassed(true, c.k_ra8_err_hw_error));
    try std.testing.expect(!modemStepPassed(true, c.k_ra8_ok));
    try std.testing.expect(modemStepPassed(false, c.k_ra8_ok));
    try std.testing.expect(!modemStepPassed(false, c.k_ra8_err_hw_error));
    try std.testing.expect(!modemStepPassed(false, c.k_ra8_err_hw_timeout));
}

// MC/DC: Decision `sim_ready && signal_ok && registered && attached && cme_ok` (5 conditions, 6 vectors).
test "modem_at_demo: run verdict MC/DC" {
    try std.testing.expect(modemRunOk(true, true, true, true, true));
    try std.testing.expect(!modemRunOk(false, true, true, true, true));
    try std.testing.expect(!modemRunOk(true, false, true, true, true));
    try std.testing.expect(!modemRunOk(true, true, false, true, true));
    try std.testing.expect(!modemRunOk(true, true, true, false, true));
    try std.testing.expect(!modemRunOk(true, true, true, true, false));
}

test "modem_at_demo: parse first uint" {
    var v: u32 = k_modem_val_multi_digit;
    try std.testing.expect(modemParseFirstUint("+CSQ: 17,99", &v));
    try std.testing.expectEqual(@as(u32, 17), v);
    try std.testing.expect(modemParseFirstUint("+CGATT: 1", &v));
    try std.testing.expectEqual(@as(u32, 1), v);
    try std.testing.expect(modemParseFirstUint("+CGATT:0", &v));
    try std.testing.expectEqual(@as(u32, 0), v);
    try std.testing.expect(!modemParseFirstUint("OK", &v));
    try std.testing.expect(!modemParseFirstUint("+CPIN: READY", &v));
    try std.testing.expect(!modemParseFirstUint(null, &v));
    try std.testing.expect(!modemParseFirstUint("+CSQ: 1", null));
}

test "modem_at_demo: parse last uint" {
    var v: u32 = k_modem_val_single_digit;
    try std.testing.expect(modemParseLastUint("+CREG: 1", &v));
    try std.testing.expectEqual(@as(u32, 1), v);
    try std.testing.expect(modemParseLastUint("+CREG: 1,5", &v));
    try std.testing.expectEqual(@as(u32, 5), v);
    try std.testing.expect(modemParseLastUint("+CREG: 0,1", &v));
    try std.testing.expectEqual(@as(u32, 1), v);
    try std.testing.expect(!modemParseLastUint("+CREG: ", &v));
    try std.testing.expect(!modemParseLastUint(null, &v));
    try std.testing.expect(!modemParseLastUint("+CREG: 1", null));
}

test "modem_at_demo: line contains" {
    try std.testing.expect(modemLineContains("+CPIN: READY", "READY"));
    try std.testing.expect(modemLineContains("READY", "READY"));
    try std.testing.expect(!modemLineContains("+CPIN: SIM PIN", "READY"));
    try std.testing.expect(!modemLineContains("READ", "READY"));
    try std.testing.expect(!modemLineContains(null, "READY"));
    try std.testing.expect(!modemLineContains("READY", null));
}

const k_t_fifo_cap: usize = 1024;
const k_t_cmd_cap: usize = 64;

const TFifoState = struct {
    buf: [k_t_fifo_cap]u8 = @splat(0),
    head: u16 = 0,
    tail: u16 = 0,
};

const TModemIo = struct {
    modem_to_mcu: TFifoState = .{},
    cmd: [k_t_cmd_cap]u8 = @splat(0),
    cmd_len: u16 = 0,
};

var s_io: TModemIo = .{};

const TReply = struct {
    cmd: []const u8,
    resp: []const u8,
};

const k_t_script = [_]TReply{
    .{ .cmd = "AT", .resp = "\r\nOK\r\n" },
    .{ .cmd = "ATE0", .resp = "\r\nOK\r\n" },
    .{ .cmd = "AT+CMEE=1", .resp = "\r\nOK\r\n" },
    .{ .cmd = "AT+CPIN?", .resp = "\r\n+CPIN: READY\r\n\r\nOK\r\n" },
    .{ .cmd = "AT+CSQ", .resp = "\r\n+CSQ: 17,99\r\n\r\nOK\r\n" },
    .{ .cmd = "AT+CREG=1", .resp = "\r\nOK\r\n\r\n+CREG: 1\r\n" },
    .{ .cmd = "AT+CREG?", .resp = "\r\n+CREG: 1,1\r\n\r\nOK\r\n" },
    .{ .cmd = "AT+CGATT?", .resp = "\r\n+CGATT: 1\r\n\r\nOK\r\n" },
};
const k_t_cme_error = "\r\n+CME ERROR: 4\r\n";

fn fifoPush(f: *TFifoState, b: u8) void {
    if (f.tail < k_t_fifo_cap) {
        f.buf[f.tail] = b;
        f.tail += 1;
    }
}

fn fifoPushStr(f: *TFifoState, s: []const u8) void {
    for (s) |ch| {
        fifoPush(f, ch);
    }
}

fn modemAnswer() void {
    const cmd = s_io.cmd[0..s_io.cmd_len];
    for (k_t_script) |entry| {
        if (std.mem.eql(u8, cmd, entry.cmd)) {
            fifoPushStr(&s_io.modem_to_mcu, entry.resp);
            s_io.cmd_len = 0;
            return;
        }
    }
    fifoPushStr(&s_io.modem_to_mcu, k_t_cme_error);
    s_io.cmd_len = 0;
}

fn tTx(ctx: ?*anyopaque, byte: u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    if (byte == '\r') {
        modemAnswer();
    } else if (byte != '\n') {
        if (s_io.cmd_len < k_t_cmd_cap - 1) {
            s_io.cmd[s_io.cmd_len] = byte;
            s_io.cmd_len += 1;
        }
    }
    return c.k_ra8_ok;
}

fn tRx(ctx: ?*anyopaque, out: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    const f = &s_io.modem_to_mcu;
    if (f.head >= f.tail) {
        return c.k_ra8_err_no_data;
    }
    out.* = f.buf[f.head];
    f.head += 1;
    return c.k_ra8_ok;
}

fn tNow(ctx: ?*anyopaque) callconv(.c) u32 {
    _ = ctx;
    return 0;
}

var s_fake_ms: u32 = 0;

fn tNowAdvancing(ctx: ?*anyopaque) callconv(.c) u32 {
    _ = ctx;
    s_fake_ms += 1;
    return s_fake_ms;
}

fn tTxSilent(ctx: ?*anyopaque, byte: u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = byte;
    return c.k_ra8_ok;
}

fn tRxEmpty(ctx: ?*anyopaque, out: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = out;
    return c.k_ra8_err_no_data;
}

var s_e2e_creg_stat: u8 = 0;
var s_e2e_creg_seen: bool = false;

fn tOnCreg(line: [*c]const u8, ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
    var stat: u32 = 0;
    if (modemParseLastUint(line, &stat)) {
        s_e2e_creg_stat = @truncate(stat);
        s_e2e_creg_seen = true;
    }
}

var s_e2e_line: [k_modem_line_cap]u8 = @splat(0);

test "modem_at_demo: end-to-end PASS" {
    s_io = .{};
    s_e2e_creg_stat = 0;
    s_e2e_creg_seen = false;

    var cfg = std.mem.zeroes(c.ra8_modem_at_cfg_t);
    cfg.io.tx_byte = tTx;
    cfg.io.rx_byte = tRx;
    cfg.io.now_ms = tNow;
    cfg.io.ctx = null;
    cfg.line_buf = &s_e2e_line[0];
    cfg.line_buf_len = s_e2e_line.len;
    cfg.default_timeout_ms = 2000;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_modem_at_init(&cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_modem_at_register_unsolicited_handler("+CREG:", tOnCreg, null),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_modem_at_send_cmd("AT", null, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_modem_at_send_cmd("ATE0", null, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_modem_at_send_cmd("AT+CMEE=1", null, 0));

    var cap: [k_modem_capture_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_modem_at_send_cmd_capture("AT+CPIN?", &cap[0], cap.len, 0),
    );
    const sim_ready = modemLineContains(&cap[0], "READY");
    try std.testing.expect(sim_ready);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_modem_at_send_cmd_capture("AT+CSQ", &cap[0], cap.len, 0),
    );
    var rssi: u32 = k_t_csq_unknown;
    try std.testing.expect(modemParseFirstUint(&cap[0], &rssi));
    try std.testing.expectEqual(@as(u32, 17), rssi);
    const signal_ok = modemSignalValid(rssi);
    try std.testing.expect(signal_ok);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_modem_at_send_cmd("AT+CREG=1", null, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_modem_at_poll());
    try std.testing.expect(s_e2e_creg_seen);
    try std.testing.expectEqual(@as(u8, @intCast(k_t_creg_home)), s_e2e_creg_stat);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_modem_at_send_cmd("AT+CREG?", null, 0));
    const registered = s_e2e_creg_seen and modemCregRegistered(s_e2e_creg_stat);
    try std.testing.expect(registered);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_modem_at_send_cmd_capture("AT+CGATT?", &cap[0], cap.len, 0),
    );
    var flag: u32 = k_t_cgatt_detached;
    try std.testing.expect(modemParseFirstUint(&cap[0], &flag));
    const attached = flag == k_t_cgatt_attached;
    try std.testing.expect(attached);

    const cme_err = c.ra8_modem_at_send_cmd("AT+NOSUCHCMD", null, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, cme_err);
    const cme_ok = modemStepPassed(true, cme_err);
    try std.testing.expect(cme_ok);

    try std.testing.expect(modemRunOk(sim_ready, signal_ok, registered, attached, cme_ok));
}

test "modem_at_demo: no-modem timeout" {
    s_fake_ms = 0;

    var cfg = std.mem.zeroes(c.ra8_modem_at_cfg_t);
    cfg.io.tx_byte = tTxSilent;
    cfg.io.rx_byte = tRxEmpty;
    cfg.io.now_ms = tNowAdvancing;
    cfg.io.ctx = null;
    cfg.line_buf = &s_e2e_line[0];
    cfg.line_buf_len = s_e2e_line.len;
    cfg.default_timeout_ms = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_modem_at_init(&cfg));
    const err = c.ra8_modem_at_send_cmd("AT", null, 1);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, err);
    try std.testing.expect(!modemStepPassed(false, err));
}
