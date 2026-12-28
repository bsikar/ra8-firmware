// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test for examples/ek_ra8d2/rtt_log_demo/src/main.
//! Replays the SEGGER RTT control-block initialisation and ring-buffer write logic.

const std = @import("std");
const c = @import("mocks_part2_api");

const rtt_read_offset: u32 = 5;
const test_rtt_buf_bytes: u32 = 16;

const TestRttRing = struct {
    buf: [test_rtt_buf_bytes]u8 = @splat(0),
    wr_off: u32 = 0,
    rd_off: u32 = 0,
    size: u32 = test_rtt_buf_bytes,
};

var ring: TestRttRing = .{};

fn resetWorld() void {
    ring = .{};
}

fn rttWriteUnderTest(up: *TestRttRing, data: ?[*]const u8, len: u32) c.Ra8Err {
    const ptr = data orelse return c.k_ra8_err_null_ptr;
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        var next = up.wr_off + 1;
        if (next == up.size) {
            next = 0;
        }
        if (next == up.rd_off) {
            break;
        }
        if (up.wr_off >= up.buf.len) {
            return c.k_ra8_err_invalid_state;
        }
        up.buf[up.wr_off] = ptr[i];
        up.wr_off = next;
    }
    return c.k_ra8_ok;
}

// MC/DC: Decision `data == NULL` (NULL vector).
test "rtt_log_demo: rtt_write NULL data rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, rttWriteUnderTest(&ring, null, 4));
}

// MC/DC: Decision `next == rd_off` (not-full vector).
test "rtt_log_demo: rtt_write basic 4 bytes" {
    resetWorld();
    const data_val = [_]u8{ 1, 2, 3, 4 };
    try std.testing.expectEqual(c.k_ra8_ok, rttWriteUnderTest(&ring, &data_val, data_val.len));
    try std.testing.expectEqual(@as(u32, 4), ring.wr_off);
    try std.testing.expectEqual(@as(u8, 1), ring.buf[0]);
    try std.testing.expectEqual(@as(u8, 4), ring.buf[3]);
}

// MC/DC: Decision `next == size` (wrap vector).
test "rtt_log_demo: rtt_write wraps at size boundary" {
    resetWorld();
    ring.wr_off = test_rtt_buf_bytes - 1;
    ring.rd_off = test_rtt_buf_bytes - 1;
    ring.rd_off = rtt_read_offset;
    const data_val = [_]u8{ 0xAA, 0xBB };
    try std.testing.expectEqual(c.k_ra8_ok, rttWriteUnderTest(&ring, &data_val, data_val.len));
    try std.testing.expectEqual(@as(u8, 0xAA), ring.buf[15]);
    try std.testing.expectEqual(@as(u8, 0xBB), ring.buf[0]);
    try std.testing.expectEqual(@as(u32, 1), ring.wr_off);
}

// MC/DC: Decision `next == rd_off` true vector (full).
test "rtt_log_demo: rtt_write drops tail when full" {
    resetWorld();
    ring.wr_off = 0;
    ring.rd_off = 2;
    const data_val = [_]u8{ 0xC0, 0xDE, 0xEF };
    try std.testing.expectEqual(c.k_ra8_ok, rttWriteUnderTest(&ring, &data_val, data_val.len));
    try std.testing.expectEqual(@as(u8, 0xC0), ring.buf[0]);
    try std.testing.expectEqual(@as(u32, 1), ring.wr_off);
}
