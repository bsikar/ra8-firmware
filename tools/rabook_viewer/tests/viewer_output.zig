//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exact-byte, bounded-RAM, and broken-pipe viewer output tests.
//! Exercises every typed diagnostic writer over caller-owned RAM, proves a
//! full sink reports its accepted prefix, and verifies the production
//! raw-descriptor adapter maps a closed pipe to a canonical error.

const std = @import("std");
const abi = @import("viewer_api");
const posix = @import("ra8_posix");

const k_test_capture_bytes: usize = 1024;
const k_test_short_bytes: usize = 7;

var s_capture: [k_test_capture_bytes]u8 = @splat(0);
var s_short: [k_test_short_bytes]u8 = @splat(0);

fn emitGolden(output: *abi.ra8_io_stream_t) abi.ra8_err_t {
    var err = abi.priv_viewer_output_usage(output, "viewer");
    if (err == abi.k_ra8_ok) {
        err = abi.priv_viewer_output_capacity(output, "cache", 1234567890123, 17);
    }
    if (err == abi.k_ra8_ok) {
        err = abi.priv_viewer_output_index_error(output, "render page ", 7, 0x1A);
    }
    if (err == abi.k_ra8_ok) {
        err = abi.priv_viewer_output_error(output, "write tile ppm", 0x2B);
    }
    if (err == abi.k_ra8_ok) {
        err = abi.priv_viewer_output_open_error(output, "book.jof", 0x3C);
    }
    if (err == abi.k_ra8_ok) {
        err = abi.priv_viewer_output_opened(output, "book.jof", 4);
    }
    if (err == abi.k_ra8_ok) {
        err = abi.priv_viewer_output_wrote(output, "out.ppm");
    }
    if (err == abi.k_ra8_ok) {
        err = abi.priv_viewer_output_tile(output, 9, 800, 600, "tile.ppm");
    }
    if (err == abi.k_ra8_ok) {
        err = abi.priv_viewer_output_container(output, 7, "gif", "image/gif");
    }
    if (err == abi.k_ra8_ok) {
        err = abi.priv_viewer_output_text(output, "dump ppm failed\n");
    }
    return err;
}

test "viewer output exact RAM capture" {
    const expected =
        "usage: viewer <file.jof> [--headless]\n" ++
        "         [--dump-ppm PATH [--page N | --dump-tile N]]\n" ++
        "  window: resizable, fit-to-width, continuous scroll " ++
        "(wheel/trackpad/PageUp-Dn/Home/End)\n" ++
        "cache workspace requires 1234567890123 bytes, supplied 17 bytes\n" ++
        "render page 7 failed: 0x1a\n" ++
        "write tile ppm failed: 0x2b\n" ++
        "open 'book.jof' failed: 0x3c\n" ++
        "opened 'book.jof': 4 page(s)\n" ++
        "wrote out.ppm\n" ++
        "wrote tile 9 (800x600) -> tile.ppm\n" ++
        "  page 7 holds a gif container (image/gif)\n" ++
        "dump ppm failed\n";

    var output: abi.ra8_io_stream_t = std.mem.zeroes(abi.ra8_io_stream_t);
    var state: abi.ra8_io_stream_ram_state_t = std.mem.zeroes(abi.ra8_io_stream_ram_state_t);
    var used: u32 = 0;

    try std.testing.expectEqual(
        abi.k_ra8_ok,
        abi.ra8_io_stream_ram_init(&output, &state, &s_capture, s_capture.len),
    );
    try std.testing.expectEqual(abi.k_ra8_ok, emitGolden(&output));
    try std.testing.expectEqual(abi.k_ra8_ok, abi.ra8_io_stream_ram_used(&state, &used));
    try std.testing.expectEqualStrings(expected, s_capture[0..used]);
}

test "viewer output short RAM capture preserves prefix" {
    var output: abi.ra8_io_stream_t = std.mem.zeroes(abi.ra8_io_stream_t);
    var state: abi.ra8_io_stream_ram_state_t = std.mem.zeroes(abi.ra8_io_stream_ram_state_t);
    var used: u32 = 0;

    try std.testing.expectEqual(
        abi.k_ra8_ok,
        abi.ra8_io_stream_ram_init(&output, &state, &s_short, s_short.len),
    );
    try std.testing.expectEqual(
        abi.k_ra8_err_no_mem,
        abi.priv_viewer_output_usage(&output, "viewer"),
    );
    try std.testing.expectEqual(abi.k_ra8_ok, abi.ra8_io_stream_ram_used(&state, &used));
    try std.testing.expectEqual(@as(u32, s_short.len), used);
    try std.testing.expectEqualStrings("usage: ", &s_short);
}

test "viewer output maps broken POSIX pipe to comm error" {
    var empty_mask: std.c.sigset_t = undefined;
    _ = std.c.sigemptyset(&empty_mask);
    var action: std.c.Sigaction = .{
        .handler = .{ .handler = std.c.SIG.IGN },
        .mask = empty_mask,
        .flags = 0,
    };
    try std.testing.expectEqual(@as(c_int, 0), std.c.sigaction(std.c.SIG.PIPE, &action, null));

    var descriptors: [2]c_int = .{ -1, -1 };
    try std.testing.expectEqual(@as(c_int, 0), std.c.pipe(&descriptors));
    _ = std.c.close(descriptors[0]);
    defer _ = std.c.close(descriptors[1]);

    var output: abi.ra8_io_stream_t = std.mem.zeroes(abi.ra8_io_stream_t);
    var state: posix.ra8_io_stream_posix_state_t = std.mem.zeroes(posix.ra8_io_stream_posix_state_t);
    try std.testing.expectEqual(
        abi.k_ra8_ok,
        posix.abi.ra8_io_stream_posix_init(@ptrCast(&output), &state, descriptors[1]),
    );
    try std.testing.expectEqual(
        abi.k_ra8_err_comm_error,
        abi.priv_viewer_output_wrote(&output, "closed"),
    );
}
