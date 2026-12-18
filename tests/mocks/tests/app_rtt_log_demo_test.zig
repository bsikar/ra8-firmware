// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test for examples/ek_ra8d2/hw_validated/hil/rtt_log_demo/src/main.c.
//! Replays the SEGGER RTT control-block initialisation and ring-buffer write logic.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_rtt_read_offset: u32 = 5;
const k_test_rtt_buf_bytes: u32 = 16;

const TestRttRing = struct {
    buf: [k_test_rtt_buf_bytes]u8 = @splat(0),
    wr_off: u32 = 0,
    rd_off: u32 = 0,
    size: u32 = k_test_rtt_buf_bytes,
};

var s_ring: TestRttRing = .{};

fn resetWorld() void {
    s_ring = .{};
}

fn rttWriteUnderTest(up: *TestRttRing, data: ?[*]const u8, len: u32) c.ra8_err_t {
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
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, rttWriteUnderTest(&s_ring, null, 4));
}

// MC/DC: Decision `next == rd_off` (not-full vector).
test "rtt_log_demo: rtt_write basic 4 bytes" {
    resetWorld();
    const k_data = [_]u8{ 1, 2, 3, 4 };
    try std.testing.expectEqual(c.k_ra8_ok, rttWriteUnderTest(&s_ring, &k_data, k_data.len));
    try std.testing.expectEqual(@as(u32, 4), s_ring.wr_off);
    try std.testing.expectEqual(@as(u8, 1), s_ring.buf[0]);
    try std.testing.expectEqual(@as(u8, 4), s_ring.buf[3]);
}

// MC/DC: Decision `next == size` (wrap vector).
test "rtt_log_demo: rtt_write wraps at size boundary" {
    resetWorld();
    s_ring.wr_off = k_test_rtt_buf_bytes - 1;
    s_ring.rd_off = k_test_rtt_buf_bytes - 1;
    s_ring.rd_off = k_rtt_read_offset;
    const k_data = [_]u8{ 0xAA, 0xBB };
    try std.testing.expectEqual(c.k_ra8_ok, rttWriteUnderTest(&s_ring, &k_data, k_data.len));
    try std.testing.expectEqual(@as(u8, 0xAA), s_ring.buf[15]);
    try std.testing.expectEqual(@as(u8, 0xBB), s_ring.buf[0]);
    try std.testing.expectEqual(@as(u32, 1), s_ring.wr_off);
}

// MC/DC: Decision `next == rd_off` true vector (full).
test "rtt_log_demo: rtt_write drops tail when full" {
    resetWorld();
    s_ring.wr_off = 0;
    s_ring.rd_off = 2;
    const k_data = [_]u8{ 0xC0, 0xDE, 0xEF };
    try std.testing.expectEqual(c.k_ra8_ok, rttWriteUnderTest(&s_ring, &k_data, k_data.len));
    try std.testing.expectEqual(@as(u8, 0xC0), s_ring.buf[0]);
    try std.testing.expectEqual(@as(u32, 1), s_ring.wr_off);
}
