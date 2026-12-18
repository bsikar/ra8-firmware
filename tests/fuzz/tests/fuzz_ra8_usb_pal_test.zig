// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/fuzz/src/fuzz_ra8_usb_pal.c`.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");
const fuzz_common = @import("fuzz_common.zig");

const min_input: usize = 5;
const max_input: usize = 1024;
const recv_cap: usize = 1024;
const hdr_bytes: usize = 4;
const ep_dir_bit: u8 = 0x80;
const ep_addr_mask: u8 = 0x7F;
const ep_type_mod: u8 = 4;

var s_initialized: bool = false;
var s_recv_buf: [recv_cap]u8 = undefined;

fn fuzzPalSetup() bool {
    _ = c.ra8_mstp_init();
    _ = c.ra8_usb_pal_deinit();
    if (c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs) != c.k_ra8_ok) return false;
    if (c.ra8_usb_pal_attach(true) != c.k_ra8_ok) return false;
    return true;
}

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len < min_input or data.len > max_input) return;
    if (!s_initialized) {
        if (!fuzzPalSetup()) return;
        s_initialized = true;
    }

    const raw_desc = data[0];
    const ep_addr = raw_desc & ep_addr_mask;
    const dir_bit = raw_desc & ep_dir_bit;
    const dir: c.ra8_usb_pal_ep_dir_t = if (dir_bit != 0)
        c.k_ra8_usb_pal_ep_dir_in
    else
        c.k_ra8_usb_pal_ep_dir_out;
    const ep_type: c.ra8_usb_pal_ep_type_t = @intCast(data[1] % ep_type_mod);
    const max_packet: u16 = @as(u16, data[2]) | (@as(u16, data[3]) << 8);

    _ = c.ra8_usb_pal_ep_open(ep_addr, dir, ep_type, max_packet);

    const payload = data[hdr_bytes..];
    _ = c.ra8_usb_pal_ep_send(ep_addr, payload.ptr, @intCast(payload.len));

    var cap: u16 = @intCast(s_recv_buf.len);
    _ = c.ra8_usb_pal_ep_recv(ep_addr, &s_recv_buf, &cap);
}

const seed_short = [_]u8{ 0x01, 0x02 };
const seed_bulk_in = [_]u8{ 0x81, 0x02, 0x40, 0x00, 0xDE, 0xAD, 0xBE, 0xEF };
const seed_ctrl_out = [_]u8{ 0x00, 0x00, 0x08, 0x00, 0x80, 0x06, 0x00, 0x01 };
const corpus = [_][]const u8{ &seed_short, &seed_bulk_in, &seed_ctrl_out };

test "usb_pal exercises endpoint open/send/recv safely" {
    for (corpus) |item| fuzzOne(item);
}

test "fuzz: usb_pal endpoint dispatch" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            var buf: [max_input]u8 = undefined;
            fuzzOne(fuzz_common.nextInput(smith, &buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
