// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_modem_at = @import("fw_modem_at");
const fuzz_common = @import("fuzz_common.zig");

const err = fw_core.err;

const default_timeout_ms: u8 = 50;
const line_buf_len: usize = 256;
const max_input: usize = 4096;

var rx_data: []const u8 = &.{};
var rx_pos: usize = 0;
var test_now_ms: u32 = 0;
var test_line_buf: [line_buf_len]u8 = undefined;

fn fuzzTx(_: ?*anyopaque, _: u8) err.Err {
    return err.ok;
}

fn fuzzRx(_: ?*anyopaque, out: *u8) err.Err {
    if (rx_pos >= rx_data.len) {
        return err.no_data;
    }
    out.* = rx_data[rx_pos];
    rx_pos += 1;
    return err.ok;
}

fn fuzzNow(_: ?*anyopaque) u32 {
    test_now_ms += 1;
    return test_now_ms;
}

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;

    rx_data = data;
    rx_pos = 0;
    test_now_ms = 0;

    var cfg: fw_modem_at.Cfg = .{
        .io = .{
            .tx_byte = fuzzTx,
            .rx_byte = fuzzRx,
            .now_ms = fuzzNow,
            .ctx = null,
        },
        .line_buf = &test_line_buf,
        .default_timeout_ms = default_timeout_ms,
    };
    if (fw_modem_at.init(&cfg) != err.ok) return;
    _ = fw_modem_at.sendCmd("AT", "OK", default_timeout_ms);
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
