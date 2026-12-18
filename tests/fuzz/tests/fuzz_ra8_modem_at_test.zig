// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/fuzz/src/fuzz_ra8_modem_at.c`.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");
const fuzz_common = @import("fuzz_common.zig");

const default_timeout_ms: u8 = 50;
const line_buf_len: usize = 256;
const max_input: usize = 4096;

var s_rx_data: []const u8 = &.{};
var s_rx_pos: usize = 0;
var s_now_ms: u32 = 0;
var s_line_buf: [line_buf_len]u8 = undefined;

fn fuzzTx(_: ?*anyopaque, _: u8) callconv(.c) c.ra8_err_t {
    return c.k_ra8_ok;
}

fn fuzzRx(_: ?*anyopaque, out: ?*u8) callconv(.c) c.ra8_err_t {
    if (s_rx_pos >= s_rx_data.len) {
        return c.k_ra8_err_no_data;
    }
    if (out) |ptr| {
        ptr.* = s_rx_data[s_rx_pos];
    }
    s_rx_pos += 1;
    return c.k_ra8_ok;
}

fn fuzzNow(_: ?*anyopaque) callconv(.c) u32 {
    s_now_ms += 1;
    return s_now_ms;
}

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;

    s_rx_data = data;
    s_rx_pos = 0;
    s_now_ms = 0;

    var cfg: c.fw_modem_at_cfg_t = .{
        .io = .{
            .tx_byte = fuzzTx,
            .rx_byte = fuzzRx,
            .now_ms = fuzzNow,
            .ctx = null,
        },
        .line_buf = &s_line_buf,
        .line_buf_len = @intCast(s_line_buf.len),
        .default_timeout_ms = default_timeout_ms,
    };
    if (c.fw_modem_at_init(&cfg) != c.k_ra8_ok) return;
    _ = c.fw_modem_at_send_cmd("AT", "OK", default_timeout_ms);
}

const seed_ok = "OK\r\n";
const seed_err = "ERROR\r\n";
const seed_cme = "+CME ERROR: 10\r\n";
const seed_junk = "\xff\x00\xfe\r\n+CREG: 0,1\r\n";
const corpus = [_][]const u8{ seed_ok, seed_err, seed_cme, seed_junk };

test "modem_at parser handles valid and hostile responses safely" {
    for (corpus) |item| fuzzOne(item);
}

test "fuzz: modem_at response parser" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            var buf: [max_input]u8 = undefined;
            fuzzOne(fuzz_common.nextInput(smith, &buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
